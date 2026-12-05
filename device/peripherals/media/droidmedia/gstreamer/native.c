// SPDX-License-Identifier: LGPL-2.1-or-later
#include "native.h"

#include <errno.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>

#define RETRY_USEC 1000000

const char *droid_caps_mime(const GstStructure *caps)
{
    static const struct { const char *name, *mime; } types[] = {
        {"video/x-h264", "video/avc"},
        {"video/x-h265", "video/hevc"},
        {"video/x-vp9", "video/x-vnd.on2.vp9"},
        {"audio/x-opus", "audio/opus"},
        {"audio/x-vorbis", "audio/vorbis"},
        {"audio/x-flac", "audio/flac"},
    };
    if (gst_structure_has_name(caps, "audio/mpeg")) {
        gint version;
        if (gst_structure_get_int(caps, "mpegversion", &version))
            return version == 1 ? "audio/mpeg" : "audio/mp4a-latm";
    }
    for (gsize i = 0; i < G_N_ELEMENTS(types); i++)
        if (gst_structure_has_name(caps, types[i].name))
            return types[i].mime;
    return NULL;
}

static GstBuffer *vorbis_config(const GValue *headers)
{
    if (gst_value_array_get_size(headers) != 3)
        return NULL;
    GstBuffer *packets[3];
    gsize sizes[3];
    guint total = 1;
    for (guint i = 0; i < 3; i++) {
        const GValue *value = gst_value_array_get_value(headers, i);
        if (!GST_VALUE_HOLDS_BUFFER(value))
            return NULL;
        packets[i] = gst_value_get_buffer(value);
        sizes[i] = gst_buffer_get_size(packets[i]);
        if (sizes[i] > 32768)
            return NULL;
        total += sizes[i] + (i < 2 ? sizes[i] / 255 + 1 : 0);
    }
    GstBuffer *config = gst_buffer_new_allocate(NULL, total, NULL);
    GstMapInfo mapping;
    if (!config)
        return NULL;
    if (!gst_buffer_map(config, &mapping, GST_MAP_WRITE)) {
        gst_buffer_unref(config);
        return NULL;
    }
    guint8 *out = mapping.data;
    *out++ = 2;
    for (guint i = 0; i < 2; i++) {
        gsize size = sizes[i];
        while (size >= 255) {
            *out++ = 255;
            size -= 255;
        }
        *out++ = size;
    }
    for (guint i = 0; i < 3; i++) {
        gst_buffer_extract(packets[i], 0, out, sizes[i]);
        out += sizes[i];
    }
    gst_buffer_unmap(config, &mapping);
    return config;
}

GstBuffer *droid_caps_config(const GstStructure *caps)
{
    const GValue *value = gst_structure_get_value(caps, "codec_data");
    if (value && GST_VALUE_HOLDS_BUFFER(value))
        return gst_buffer_ref(gst_value_get_buffer(value));
    const GValue *headers = gst_structure_get_value(caps, "streamheader");
    if (!headers || !GST_VALUE_HOLDS_ARRAY(headers) || !gst_value_array_get_size(headers))
        return NULL;
    if (gst_structure_has_name(caps, "audio/x-vorbis"))
        return vorbis_config(headers);
    if (gst_structure_has_name(caps, "audio/x-opus")) {
        const GValue *first = gst_value_array_get_value(headers, 0);
        if (GST_VALUE_HOLDS_BUFFER(first))
            return gst_buffer_ref(gst_value_get_buffer(first));
    }
    return NULL;
}

static int exchange(int fd, struct codec_msg *msg, int input)
{
    int output;
    int status = codec_exchange(fd, msg, input, &output);
    if (output >= 0)
        close(output);
    return status;
}

void droid_close(struct droid_session *session)
{
    if (session->fd >= 0)
        close(session->fd);
    session->fd = -1;
    session->submitted = FALSE;
    session->drained = FALSE;
}

static int export_buffer(GstBuffer *buffer)
{
    GstMapInfo data;
    if (!gst_buffer_map(buffer, &data, GST_MAP_READ))
        return -EIO;
    const int fd = codec_memfd(data.data, data.size);
    gst_buffer_unmap(buffer, &data);
    return fd;
}

gboolean droid_open(struct droid_session *session, struct codec_msg *parameters,
                    const char *mime, GstBuffer *config)
{
    droid_close(session);
    if (!mime)
        return FALSE;
    int fd = codec_connect();
    if (fd < 0)
        return FALSE;
    struct codec_msg request = *parameters;
    request.op = CODEC_OPEN;
    g_strlcpy(request.mime, mime, sizeof request.mime);
    const int input = config ? export_buffer(config) : -1;
    if (config && input < 0) {
        close(fd);
        return FALSE;
    }
    request.size = config ? gst_buffer_get_size(config) : 0;
    const int status = exchange(fd, &request, input);
    if (input >= 0)
        close(input);
    if (status) {
        GST_INFO_OBJECT(session->element, "Broker rejected %s (%d)", mime, status);
        close(fd);
        return FALSE;
    }
    session->fd = fd;
    return TRUE;
}

gboolean droid_flush(struct droid_session *session)
{
    if (session->fd < 0)
        return TRUE;
    if (exchange(session->fd, &(struct codec_msg){.op = CODEC_FLUSH}, -1))
        return FALSE;
    session->submitted = FALSE;
    session->drained = FALSE;
    return TRUE;
}

static GstFlowReturn broker_error(struct droid_session *session, const char *op, int error)
{
    GST_ELEMENT_ERROR(session->element, STREAM, FAILED,
                      ("The native codec broker could not %s", op), ("broker status %d", error));
    return GST_FLOW_ERROR;
}

static void unmap_packet(gpointer owner)
{
    GBytes *packet = owner;
    g_bytes_unref(packet);
}

struct mapping {
    void *address;
    gsize length;
};

static void release_mapping(gpointer opaque)
{
    struct mapping *mapping = opaque;
    munmap(mapping->address, mapping->length);
    g_free(mapping);
}

static GstBuffer *import_buffer(int fd, gsize size)
{
    void *address = mmap(NULL, size, PROT_READ, MAP_PRIVATE, fd, 0);
    if (address == MAP_FAILED)
        return NULL;
    struct mapping *mapping = g_new(struct mapping, 1);
    *mapping = (struct mapping){address, size};
    GBytes *packet = g_bytes_new_with_free_func(address, size, release_mapping, mapping);
    return gst_buffer_new_wrapped_full(GST_MEMORY_FLAG_READONLY, address, size, 0,
                                       size, packet, unmap_packet);
}

GstFlowReturn droid_receive(struct droid_session *session, DroidOutput output,
                            gpointer self, gboolean eos)
{
    const gint64 deadline = g_get_monotonic_time() + 3 * RETRY_USEC;
    for (;;) {
        struct codec_msg msg = {.op = CODEC_PULL};
        int fd;
        int result = codec_exchange(session->fd, &msg, -1, &fd);
        if (result == -EAGAIN && !eos)
            return GST_FLOW_OK;
        if (result == -EAGAIN && g_get_monotonic_time() < deadline) {
            g_usleep(1000);
            continue;
        }
        if (result < 0) {
            if (fd >= 0)
                close(fd);
            return broker_error(session, "retrieve codec output", result);
        }
        if (msg.flags & CODEC_EOS)
            return GST_FLOW_OK;
        GstBuffer *buffer = import_buffer(fd, msg.size);
        close(fd);
        if (!buffer)
            return broker_error(session, "map codec output", -EIO);
        GstFlowReturn flow = output(self, &msg, buffer);
        gst_buffer_unref(buffer);
        if (flow != GST_FLOW_OK)
            return flow;
    }
}

GstFlowReturn droid_process(struct droid_session *session, GstBuffer *input, gint64 pts,
                            unsigned int flags, DroidOutput output, gpointer self)
{
    if (session->fd < 0)
        return GST_FLOW_NOT_NEGOTIATED;
    const int fd = export_buffer(input);
    if (fd < 0)
        return broker_error(session, "share input", fd);
    const gint64 deadline = g_get_monotonic_time() + RETRY_USEC;
    int result;
    for (;;) {
        struct codec_msg msg = {.op = CODEC_PUSH, .pts = pts, .flags = flags,
                                .size = gst_buffer_get_size(input)};
        result = exchange(session->fd, &msg, fd);
        if (result != -EAGAIN || g_get_monotonic_time() >= deadline)
            break;
        GstFlowReturn flow = droid_receive(session, output, self, FALSE);
        if (flow != GST_FLOW_OK) {
            close(fd);
            return flow;
        }
        g_usleep(1000);
    }
    close(fd);
    if (result == 0)
        session->submitted = TRUE;
    return result < 0 ? broker_error(session, "submit input", result) :
                        droid_receive(session, output, self, FALSE);
}

GstFlowReturn droid_drain(struct droid_session *session, DroidOutput output, gpointer self)
{
    if (session->fd < 0 || session->drained || !session->submitted)
        return GST_FLOW_OK;
    const int result = exchange(session->fd, &(struct codec_msg){.op = CODEC_DRAIN}, -1);
    if (result < 0)
        return broker_error(session, "drain codec", result);
    const GstFlowReturn flow = droid_receive(session, output, self, TRUE);
    session->drained = flow == GST_FLOW_OK;
    return flow;
}

static gsize packed_size(const GstVideoInfo *info)
{
    gsize width = GST_VIDEO_INFO_WIDTH(info), height = GST_VIDEO_INFO_HEIGHT(info);
    return width * height + 2 * ((width + 1) / 2) * ((height + 1) / 2);
}

static void copy_tight(GstVideoFrame *frame, guint8 *packed, gboolean to_packed)
{
    const gboolean nv12 = GST_VIDEO_FRAME_FORMAT(frame) == GST_VIDEO_FORMAT_NV12;
    for (guint plane = 0; plane < GST_VIDEO_FRAME_N_PLANES(frame); plane++) {
        guint width = GST_VIDEO_FRAME_COMP_WIDTH(frame, plane);
        const guint height = GST_VIDEO_FRAME_COMP_HEIGHT(frame, plane);
        const gint stride = GST_VIDEO_FRAME_PLANE_STRIDE(frame, plane);
        guint8 *target = GST_VIDEO_FRAME_PLANE_DATA(frame, plane);
        if (plane == 1 && nv12)
            width *= 2;
        for (guint row = 0; row < height; row++, target += stride, packed += width) {
            if (to_packed)
                memcpy(packed, target, width);
            else
                memcpy(target, packed, width);
        }
    }
}

GstBuffer *droid_pack_video(GstBuffer *input, const GstVideoInfo *info)
{
    GstVideoFrame frame;
    if (!gst_video_frame_map(&frame, info, input, GST_MAP_READ))
        return NULL;
    GstBuffer *packed = gst_buffer_new_allocate(NULL, packed_size(info), NULL);
    GstMapInfo data;
    if (packed && gst_buffer_map(packed, &data, GST_MAP_WRITE)) {
        copy_tight(&frame, data.data, TRUE);
        gst_buffer_unmap(packed, &data);
    } else {
        gst_clear_buffer(&packed);
    }
    gst_video_frame_unmap(&frame);
    return packed;
}

gboolean droid_copy_video(GstBuffer *output, GstBuffer *input, const GstVideoInfo *info)
{
    if (gst_buffer_get_size(input) != packed_size(info))
        return FALSE;
    GstVideoFrame frame;
    if (!gst_video_frame_map(&frame, info, output, GST_MAP_WRITE))
        return FALSE;
    GstMapInfo data;
    gboolean mapped = gst_buffer_map(input, &data, GST_MAP_READ);
    if (mapped) {
        if (GST_VIDEO_INFO_FORMAT(info) == GST_VIDEO_FORMAT_NV12) {
            const gsize width = GST_VIDEO_INFO_WIDTH(info), height = GST_VIDEO_INFO_HEIGHT(info);
            const gsize cw = (width + 1) / 2, ch = (height + 1) / 2;
            const guint8 *u = data.data + width * height, *v = u + cw * ch;
            guint8 *luma = GST_VIDEO_FRAME_PLANE_DATA(&frame, 0);
            guint8 *uv = GST_VIDEO_FRAME_PLANE_DATA(&frame, 1);
            const gint ystride = GST_VIDEO_FRAME_PLANE_STRIDE(&frame, 0);
            const gint uvstride = GST_VIDEO_FRAME_PLANE_STRIDE(&frame, 1);
            for (gsize row = 0; row < height; row++, luma += ystride)
                memcpy(luma, data.data + row * width, width);
            for (gsize row = 0; row < ch; row++, uv += uvstride) {
                for (gsize col = 0; col < cw; col++) {
                    uv[2 * col] = u[row * cw + col];
                    uv[2 * col + 1] = v[row * cw + col];
                }
            }
        } else {
            copy_tight(&frame, data.data, FALSE);
        }
        gst_buffer_unmap(input, &data);
    }
    gst_video_frame_unmap(&frame);
    return mapped;
}
