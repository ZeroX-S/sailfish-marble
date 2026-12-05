// SPDX-License-Identifier: MIT
#define _GNU_SOURCE
#include "backend.h"
#include "dmabuf.h"
#include "vidc.h"

#include <errno.h>
#include <fcntl.h>
#include <linux/dma-buf.h>
#include <libavcodec/bsf.h>
#include <libavutil/mem.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>

#define HW_SLOTS 64
#define HW_CODEC_CONFIG UINT32_C(0x01000000)

struct buffer_slot {
    int fd;
    void *address;
    size_t size;
};

struct hardware {
    int fd, heap;
    struct vidc_session session;
    struct buffer_slot slots[2][HW_SLOTS];
    struct codec_msg settings;
    uint32_t fourcc;
    bool drain_pending, emitted_eos;
    AVBSFContext *annexb;
    AVPacket *access_unit;
    codec_emit emit;
    void *user;
};

static uint32_t hardware_format(const struct codec_msg *msg)
{
    if (!strcmp(msg->mime, "video/avc"))
        return V4L2_PIX_FMT_H264;
    if (!strcmp(msg->mime, "video/hevc"))
        return V4L2_PIX_FMT_HEVC;
    if (!strcmp(msg->mime, "video/x-vnd.on2.vp9") && !(msg->flags & CODEC_ENCODE))
        return V4L2_PIX_FMT_VP9;
    return 0;
}

static int open_codec(const struct codec_msg *msg)
{
    const char *path = msg->flags & CODEC_ENCODE ? "/dev/video33" : "/dev/video32";
    int fd = open(path, O_RDWR | O_CLOEXEC | O_NONBLOCK | O_NOFOLLOW);
    if (fd < 0)
        return -errno;
    struct v4l2_capability caps = {0};
    int result = vidc_fd_ioctl(&fd, VIDIOC_QUERYCAP, &caps);
    const char *card = msg->flags & CODEC_ENCODE ? "msm_vidc_encoder" : "msm_vidc_decoder";
    if (result >= 0 && !strncmp((const char *)caps.card, card, sizeof caps.card))
        return fd;
    close(fd);
    return result < 0 ? result : -ENODEV;
}

int hardware_available(const struct codec_msg *msg)
{
    if (!hardware_format(msg) || access("/dev/dma_heap/qcom,system", R_OK | W_OK) < 0)
        return 0;
    int fd = open_codec(msg);
    if (fd < 0)
        return 0;
    close(fd);
    return 1;
}

static void release_slots(struct hardware *h, enum vidc_port port)
{
    for (unsigned int i = 0; i < HW_SLOTS; i++) {
        struct buffer_slot *slot = &h->slots[port][i];
        if (!slot->size)
            continue;
        if (slot->address != MAP_FAILED)
            munmap(slot->address, slot->size);
        close(slot->fd);
        slot->size = 0;
    }
}

static int allocate_slots(struct hardware *h, enum vidc_port port)
{
    struct vidc_queue *q = &h->session.queues[port];
    int result = vidc_allocate(&h->session, port, 6);
    if (result < 0)
        return result;
    size_t size = q->format.plane_fmt[0].sizeimage;
    if (size > CODEC_MAX_DATA || q->count > HW_SLOTS || size * q->count > 256U * 1024 * 1024)
        return -ENOMEM;
    for (unsigned int i = 0; i < q->count; i++) {
        struct buffer_slot *slot = &h->slots[port][i];
        slot->fd = vidc_alloc_dmabuf(h->heap, size);
        if (slot->fd < 0)
            return slot->fd;
        slot->size = size;
        slot->address = mmap(NULL, size, PROT_READ | PROT_WRITE, MAP_SHARED, slot->fd, 0);
        if (slot->address == MAP_FAILED)
            return -errno;
    }
    if (port == VIDC_CAPTURE) {
        for (unsigned int i = 0; i < q->count; i++) {
            result = vidc_enqueue(&h->session, port, i, h->slots[port][i].fd, 0,
                                  (struct timeval){0});
            if (result < 0)
                return result;
        }
        return vidc_stream_on(&h->session, port);
    }
    return 0;
}

static int emit_capture(struct hardware *h, struct vidc_buffer *buffer)
{
    struct buffer_slot *slot = &h->slots[VIDC_CAPTURE][buffer->index];
    if (buffer->flags & V4L2_BUF_FLAG_ERROR)
        return -EIO;
    if (buffer->bytes_used == buffer->data_offset)
        return 0;
    int result = vidc_sync_dmabuf(slot->fd, DMA_BUF_SYNC_START | DMA_BUF_SYNC_READ);
    if (result < 0)
        return result;
    const uint8_t *bytes = (const uint8_t *)slot->address + buffer->data_offset;
    struct codec_msg msg = {
        .pts = (int64_t)buffer->timestamp.tv_sec * INT64_C(1000000) + buffer->timestamp.tv_usec,
        .size = buffer->bytes_used - buffer->data_offset,
        .flags = buffer->flags & V4L2_BUF_FLAG_KEYFRAME ? CODEC_KEY : 0,
    };
    uint8_t *i420 = NULL;
    if (h->session.encoder) {
        if (buffer->flags & HW_CODEC_CONFIG)
            msg.flags |= CODEC_CONFIG;
    } else {
        const struct v4l2_rect *visible = &h->session.visible;
        msg.width = visible->width;
        msg.height = visible->height;
        msg.size = visible->width * visible->height * 3 / 2;
        msg.format = MARBLE_I420;
        i420 = malloc(msg.size);
        if (!i420) {
            result = -ENOMEM;
            goto done;
        }
        result = vidc_copy_nv12(&h->session.queues[VIDC_CAPTURE].format, visible, bytes,
                               buffer->bytes_used - buffer->data_offset, i420, msg.size);
        if (result < 0)
            goto done;
        unsigned int ysize = visible->width * visible->height;
        unsigned int csize = ysize / 4;
        uint8_t *uv = malloc(csize * 2);
        if (!uv) {
            result = -ENOMEM;
            goto done;
        }
        memcpy(uv, i420 + ysize, csize * 2);
        for (unsigned int i = 0; i < csize; i++) {
            i420[ysize + i] = uv[2 * i];
            i420[ysize + csize + i] = uv[2 * i + 1];
        }
        free(uv);
        bytes = i420;
    }
    result = h->emit(h->user, &msg, bytes);

done:
    free(i420);
    {
        int sync = vidc_sync_dmabuf(slot->fd, DMA_BUF_SYNC_END | DMA_BUF_SYNC_READ);
        return result ? result : sync;
    }
}

static int hardware_pull(void *state)
{
    struct hardware *h = state;
    struct vidc_session *s = &h->session;
    struct vidc_buffer buffer;
    int result;

    if (!s->encoder && s->queues[VIDC_OUTPUT].streaming) {
        while (!(result = vidc_event(s)))
            ;
        if (result != -EAGAIN)
            return result;
    }
    if (s->queues[VIDC_OUTPUT].streaming) {
        while (!(result = vidc_dequeue(s, VIDC_OUTPUT, &buffer)))
            ;
        if (result != -EAGAIN)
            return result;
    }
    if (s->queues[VIDC_CAPTURE].streaming && !h->emitted_eos) {
        while (!(result = vidc_dequeue(s, VIDC_CAPTURE, &buffer))) {
            result = emit_capture(h, &buffer);
            if (result < 0)
                return result;
            if (s->phase == VIDC_RECONFIGURE || s->phase == VIDC_DRAINED)
                break;
            if (s->phase == VIDC_RUNNING) {
                result = vidc_enqueue(s, VIDC_CAPTURE, buffer.index,
                                      h->slots[VIDC_CAPTURE][buffer.index].fd, 0,
                                      (struct timeval){0});
                if (result < 0)
                    return result;
            }
        }
        if (result < 0 && result != -EAGAIN)
            return result;
    }
    if (s->phase == VIDC_RECONFIGURE) {
        result = vidc_prepare_capture(s);
        if (result < 0)
            return result;
        release_slots(h, VIDC_CAPTURE);
        result = allocate_slots(h, VIDC_CAPTURE);
        if (result < 0)
            return result;
    }
    if (h->drain_pending && !s->draining && s->phase == VIDC_RUNNING) {
        result = vidc_drain(s);
        if (result < 0 && result != -EAGAIN)
            return result;
    }
    if (s->phase == VIDC_DRAINED && !h->emitted_eos) {
        h->emitted_eos = true;
        return h->emit(h->user, &(struct codec_msg){.flags = CODEC_EOS}, NULL);
    }
    return 0;
}

static int write_raw(struct hardware *h, struct buffer_slot *slot, const void *data, size_t size)
{
    const struct v4l2_pix_format_mplane *format = &h->session.queues[VIDC_OUTPUT].format;
    unsigned int width = h->settings.width, height = h->settings.height;
    unsigned int stride = h->settings.stride > 0 ? (unsigned int)h->settings.stride : width;
    unsigned int slice = h->settings.slice > 0 ? (unsigned int)h->settings.slice : height;
    unsigned int dst_stride = format->plane_fmt[0].bytesperline;
    size_t ysize = (size_t)stride * slice, dst_y = (size_t)dst_stride * format->height;
    if ((width | height | stride | slice) & 1U || stride < width || slice < height ||
        dst_stride < width || format->height < height || size < ysize + ysize / 2 ||
        dst_y + (size_t)(height / 2) * dst_stride > slot->size)
        return -EINVAL;
    const uint8_t *input = data;
    uint8_t *target = slot->address;
    memset(target, 0, dst_y);
    memset(target + dst_y, 0x80, slot->size - dst_y);
    for (unsigned int row = 0; row < height; row++)
        memcpy(target + (size_t)row * dst_stride, input + (size_t)row * stride, width);
    input += ysize;
    target += dst_y;
    for (unsigned int row = 0; row < height / 2; row++) {
        if (h->settings.format == MARBLE_NV12) {
            memcpy(target + (size_t)row * dst_stride, input + (size_t)row * stride, width);
        } else {
            size_t src_row = (size_t)row * (stride / 2);
            size_t dst_row = (size_t)row * dst_stride;
            for (unsigned int col = 0; col < width / 2; col++) {
                target[dst_row + 2 * col] = input[src_row + col];
                target[dst_row + 2 * col + 1] = input[ysize / 4 + src_row + col];
            }
        }
    }
    return (int)slot->size;
}

static int hardware_push(void *state, const struct codec_msg *msg, const void *data)
{
    struct hardware *h = state;
    struct vidc_queue *q = &h->session.queues[VIDC_OUTPUT];
    int result = hardware_pull(h);
    if (result < 0)
        return result;
    unsigned int index = 0;
    while (index < q->count && (q->queued & (UINTMAX_C(1) << index)))
        index++;
    if (index >= q->count)
        return -EAGAIN;

    struct buffer_slot *slot = &h->slots[VIDC_OUTPUT][index];
    if (msg->size > slot->size)
        return -EMSGSIZE;
    size_t size = msg->size;
    if (h->annexb) {
        result = av_new_packet(h->access_unit, (int)size);
        if (result < 0)
            return result;
        memcpy(h->access_unit->data, data, size);
        if (msg->flags & CODEC_KEY)
            h->access_unit->flags |= AV_PKT_FLAG_KEY;
        result = av_bsf_send_packet(h->annexb, h->access_unit);
        if (result < 0) {
            av_packet_unref(h->access_unit);
            return result;
        }
        result = av_bsf_receive_packet(h->annexb, h->access_unit);
        if (result < 0)
            return result;
        data = h->access_unit->data;
        size = h->access_unit->size;
        if (size > slot->size) {
            av_packet_unref(h->access_unit);
            return -EMSGSIZE;
        }
    }
    result = vidc_sync_dmabuf(slot->fd, DMA_BUF_SYNC_START | DMA_BUF_SYNC_WRITE);
    if (result < 0) {
        if (h->access_unit)
            av_packet_unref(h->access_unit);
        return result;
    }
    if (h->session.encoder) {
        result = write_raw(h, slot, data, size);
    } else {
        memcpy(slot->address, data, size);
        result = (int)size;
    }
    if (h->access_unit)
        av_packet_unref(h->access_unit);
    int sync = vidc_sync_dmabuf(slot->fd, DMA_BUF_SYNC_END | DMA_BUF_SYNC_WRITE);
    if (result < 0 || sync < 0)
        return result < 0 ? result : sync;
    struct timeval timestamp = {.tv_sec = msg->pts / 1000000,
                                .tv_usec = msg->pts % 1000000};
    result = vidc_enqueue(&h->session, VIDC_OUTPUT, index, slot->fd, result, timestamp);
    if (result < 0)
        return result;
    return q->streaming ? 0 : vidc_stream_on(&h->session, VIDC_OUTPUT);
}

static int hardware_bitrate(void *state, int rate)
{
    struct hardware *h = state;
    struct v4l2_control control = {.id = V4L2_CID_MPEG_VIDEO_BITRATE, .value = rate};
    return vidc_fd_ioctl(&h->fd, VIDIOC_S_CTRL, &control);
}

static int configure_hardware(struct hardware *h)
{
    int result = vidc_configure(&h->session, h->settings.flags & CODEC_ENCODE,
                                h->fourcc, h->settings.width, h->settings.height);
    if (result < 0)
        return result;
    if (h->session.encoder) {
        struct v4l2_streamparm param = {.type = V4L2_BUF_TYPE_VIDEO_OUTPUT_MPLANE,
            .parm.output.timeperframe = {1, h->settings.fps > 0 ? h->settings.fps : 30}};
        result = vidc_fd_ioctl(&h->fd, VIDIOC_S_PARM, &param);
        if (result < 0)
            return result;
        result = hardware_bitrate(h, h->settings.bitrate > 0 ? h->settings.bitrate : 1500000);
        if (result < 0)
            return result;
        result = allocate_slots(h, VIDC_CAPTURE);
        if (result < 0)
            return result;
    }
    return allocate_slots(h, VIDC_OUTPUT);
}

static int hardware_drain(void *state)
{
    struct hardware *h = state;
    h->drain_pending = true;
    if (!h->session.queues[VIDC_OUTPUT].streaming) {
        h->emitted_eos = true;
        return h->emit(h->user, &(struct codec_msg){.flags = CODEC_EOS}, NULL);
    }
    return hardware_pull(h);
}

static int hardware_flush(void *state)
{
    struct hardware *h = state;
    int result = vidc_flush(&h->session);
    if (result < 0)
        return result;
    release_slots(h, VIDC_OUTPUT);
    release_slots(h, VIDC_CAPTURE);
    h->drain_pending = false;
    h->emitted_eos = false;
    if (h->annexb)
        av_bsf_flush(h->annexb);
    return configure_hardware(h);
}

static void destroy_hardware(void *state)
{
    struct hardware *h = state;
    if (h->fd >= 0)
        close(h->fd);
    release_slots(h, VIDC_OUTPUT);
    release_slots(h, VIDC_CAPTURE);
    if (h->heap >= 0)
        close(h->heap);
    av_bsf_free(&h->annexb);
    av_packet_free(&h->access_unit);
    free(h);
}

int hardware_open(struct backend *backend, const struct codec_msg *msg, const void *data,
                  codec_emit emit, void *user)
{
    uint32_t fourcc = hardware_format(msg);
    if (!fourcc)
        return -ENOTSUP;
    if (msg->width < 1 || msg->height < 1)
        return -EINVAL;
    struct hardware *h = calloc(1, sizeof *h);
    if (!h)
        return -ENOMEM;
    h->heap = -1;
    h->fd = open_codec(msg);
    int result = h->fd;
    if (result < 0)
        goto failed;
    h->heap = open("/dev/dma_heap/qcom,system", O_RDWR | O_CLOEXEC | O_NOFOLLOW);
    if (h->heap < 0) {
        result = -errno;
        goto failed;
    }
    h->settings = *msg;
    h->fourcc = fourcc;
    h->emit = emit;
    h->user = user;
    h->session.driver_ioctl = vidc_fd_ioctl;
    h->session.driver = &h->fd;
    if (msg->size && !(msg->flags & CODEC_ENCODE) &&
        (fourcc == V4L2_PIX_FMT_H264 || fourcc == V4L2_PIX_FMT_HEVC)) {
        bool avc = fourcc == V4L2_PIX_FMT_H264;
        const AVBitStreamFilter *filter = av_bsf_get_by_name(avc ? "h264_mp4toannexb" : "hevc_mp4toannexb");
        result = filter ? av_bsf_alloc(filter, &h->annexb) : -ENOTSUP;
        if (result < 0)
            goto failed;
        AVCodecParameters *input = h->annexb->par_in;
        input->codec_type = AVMEDIA_TYPE_VIDEO;
        input->codec_id = avc ? AV_CODEC_ID_H264 : AV_CODEC_ID_HEVC;
        input->extradata = av_mallocz(msg->size + AV_INPUT_BUFFER_PADDING_SIZE);
        h->access_unit = av_packet_alloc();
        if (!input->extradata || !h->access_unit) {
            result = -ENOMEM;
            goto failed;
        }
        memcpy(input->extradata, data, msg->size);
        input->extradata_size = (int)msg->size;
        h->annexb->time_base_in = (AVRational){1, 1000000};
        result = av_bsf_init(h->annexb);
        if (result < 0)
            goto failed;
    }
    result = configure_hardware(h);
    if (result < 0)
        goto failed;
    *backend = (struct backend){h, hardware_push, hardware_pull, hardware_drain,
                                hardware_flush, hardware_bitrate, destroy_hardware};
    return 0;

failed:
    destroy_hardware(h);
    return result;
}
