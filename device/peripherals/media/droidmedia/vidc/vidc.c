// SPDX-License-Identifier: MIT
#include "vidc.h"

#include <errno.h>
#include <limits.h>
#include <stddef.h>
#include <string.h>
#include <sys/ioctl.h>

#define MAX_FRAME_EXTENT 8192U
#define MAX_BUFFER_BYTES (128U * 1024 * 1024)
#define QUEUE_BITS (sizeof(uintmax_t) * CHAR_BIT)

static enum v4l2_buf_type queue_type(enum vidc_port port)
{
    return port == VIDC_OUTPUT ? V4L2_BUF_TYPE_VIDEO_OUTPUT_MPLANE :
                                V4L2_BUF_TYPE_VIDEO_CAPTURE_MPLANE;
}

int vidc_fd_ioctl(void *driver, unsigned long request, void *arg)
{
    int rc;
    do {
        rc = ioctl(*(int *)driver, request, arg);
    } while (rc == -1 && errno == EINTR);
    return rc == -1 ? -errno : 0;
}

static int call(struct vidc_session *session, unsigned long request, void *arg)
{
    return session->driver_ioctl(session->driver, request, arg);
}

static int select_format(struct vidc_session *session, enum vidc_port port,
                         uint32_t fourcc, unsigned int width, unsigned int height)
{
    struct v4l2_format format = {
        .type = queue_type(port),
        .fmt.pix_mp = {.width = width, .height = height, .pixelformat = fourcc,
                       .field = V4L2_FIELD_NONE, .num_planes = 1},
    };
    int result = call(session, VIDIOC_S_FMT, &format);
    if (result < 0)
        return result;
    const struct v4l2_pix_format_mplane *pix = &format.fmt.pix_mp;
    if (pix->pixelformat != fourcc || pix->num_planes != 1 || !pix->width || !pix->height ||
        pix->width > MAX_FRAME_EXTENT || pix->height > MAX_FRAME_EXTENT ||
        !pix->plane_fmt[0].sizeimage || pix->plane_fmt[0].sizeimage > MAX_BUFFER_BYTES)
        return -ENOTSUP;
    if (fourcc == V4L2_PIX_FMT_NV12 && pix->plane_fmt[0].bytesperline < pix->width)
        return -ENOTSUP;

    session->queues[port].format = *pix;
    return 0;
}

int vidc_configure(struct vidc_session *session, bool encoder, uint32_t codec,
                   unsigned int width, unsigned int height)
{
    if (session->phase != VIDC_IDLE || session->queues[VIDC_OUTPUT].allocated ||
        session->queues[VIDC_CAPTURE].allocated)
        return -EBUSY;
    if (!width || !height || width > MAX_FRAME_EXTENT || height > MAX_FRAME_EXTENT)
        return -EINVAL;
    if (codec != V4L2_PIX_FMT_H264 && codec != V4L2_PIX_FMT_HEVC &&
        (codec != V4L2_PIX_FMT_VP9 || encoder))
        return -ENOTSUP;

    struct v4l2_capability caps = {0};
    int result = call(session, VIDIOC_QUERYCAP, &caps);
    if (result < 0)
        return result;
    const char *card = encoder ? "msm_vidc_encoder" : "msm_vidc_decoder";
    const uint32_t required = V4L2_CAP_STREAMING | V4L2_CAP_VIDEO_OUTPUT_MPLANE |
                              V4L2_CAP_VIDEO_CAPTURE_MPLANE;
    uint32_t device_caps = caps.capabilities & V4L2_CAP_DEVICE_CAPS ?
                           caps.device_caps : caps.capabilities;
    if (strncmp((const char *)caps.card, card, sizeof caps.card) ||
        (device_caps & required) != required)
        return -ENODEV;

    if (!encoder) {
        // An existing subscription can survive a flush. V4L2 supports
        // subscribing more than once without creating duplicate events.
        struct v4l2_event_subscription sub = {.type = V4L2_EVENT_SOURCE_CHANGE};
        result = call(session, VIDIOC_SUBSCRIBE_EVENT, &sub);
        if (result < 0)
            return result;
    }

    enum vidc_port compressed = encoder ? VIDC_CAPTURE : VIDC_OUTPUT;
    result = select_format(session, compressed, codec, width, height);
    if (!result && encoder)
        result = select_format(session, VIDC_OUTPUT, V4L2_PIX_FMT_NV12, width, height);
    if (result < 0)
        return result;
    session->encoder = encoder;
    session->visible = (struct v4l2_rect){.width = width, .height = height};
    session->phase = encoder ? VIDC_RUNNING : VIDC_WAIT_SOURCE;
    return 0;
}

static int request_buffers(struct vidc_session *session, enum vidc_port port,
                           unsigned int requested)
{
    struct v4l2_requestbuffers req = {.type = queue_type(port), .count = requested,
                                     .memory = V4L2_MEMORY_DMABUF};
    int result = call(session, VIDIOC_REQBUFS, &req);
    if (result < 0)
        return result;
    struct vidc_queue *queue = &session->queues[port];
    queue->allocated = req.count != 0;
    queue->count = req.count;
    queue->queued = 0;
    return req.count > QUEUE_BITS || (requested && !req.count) ? -ENOBUFS : 0;
}

int vidc_allocate(struct vidc_session *session, enum vidc_port port, unsigned int count)
{
    struct vidc_queue *queue = &session->queues[port];
    if (!count || count > QUEUE_BITS || queue->allocated || !queue->format.num_planes)
        return -EINVAL;
    int result = request_buffers(session, port, count);
    if (result < 0 && queue->allocated && request_buffers(session, port, 0) < 0)
        session->phase = VIDC_FAILED;
    return result;
}

int vidc_enqueue(struct vidc_session *session, enum vidc_port port, unsigned int index,
                 int dmabuf, unsigned int bytes, struct timeval timestamp)
{
    struct vidc_queue *queue = &session->queues[port];
    unsigned int capacity = queue->format.plane_fmt[0].sizeimage;
    if (session->phase == VIDC_FAILED || session->phase == VIDC_DRAINED)
        return -EPIPE;
    if (port == VIDC_OUTPUT && session->draining)
        return -EPIPE;
    if (port == VIDC_CAPTURE && (session->phase == VIDC_WAIT_LAST ||
                                 session->phase == VIDC_RECONFIGURE))
        return -EAGAIN;
    if (index >= queue->count || index >= QUEUE_BITS || dmabuf < 0 ||
        bytes > capacity || (port == VIDC_OUTPUT ? !bytes : bytes != 0))
        return -EINVAL;
    uintmax_t mask = UINTMAX_C(1) << index;
    if (queue->queued & mask)
        return -EBUSY;

    struct v4l2_plane plane = {.m.fd = dmabuf, .length = capacity, .bytesused = bytes};
    struct v4l2_buffer buffer = {.type = queue_type(port), .memory = V4L2_MEMORY_DMABUF,
                                 .index = index, .length = 1, .m.planes = &plane,
                                 .timestamp = timestamp};
    int result = call(session, VIDIOC_QBUF, &buffer);
    if (!result)
        queue->queued |= mask;
    return result;
}

int vidc_stream_on(struct vidc_session *session, enum vidc_port port)
{
    struct vidc_queue *queue = &session->queues[port];
    if (!queue->count || !queue->queued || queue->streaming || session->phase == VIDC_FAILED)
        return -EINVAL;
    enum v4l2_buf_type type = queue_type(port);
    int result = call(session, VIDIOC_STREAMON, &type);
    if (!result)
        queue->streaming = true;
    return result;
}

int vidc_event(struct vidc_session *session)
{
    struct v4l2_event event = {0};
    int result = call(session, VIDIOC_DQEVENT, &event);
    if (result < 0)
        return result;
    if (event.type != V4L2_EVENT_SOURCE_CHANGE ||
        !(event.u.src_change.changes & V4L2_EVENT_SRC_CH_RESOLUTION))
        return 0;

    if (session->phase == VIDC_WAIT_SOURCE)
        session->phase = VIDC_RECONFIGURE;
    else if (session->phase == VIDC_RUNNING)
        session->phase = VIDC_WAIT_LAST;
    return 0;
}

int vidc_dequeue(struct vidc_session *session, enum vidc_port port, struct vidc_buffer *output)
{
    struct vidc_queue *queue = &session->queues[port];
    if (!queue->streaming)
        return -EINVAL;

    struct v4l2_plane plane = {0};
    struct v4l2_buffer buffer = {.type = queue_type(port), .memory = V4L2_MEMORY_DMABUF,
                                 .length = 1, .m.planes = &plane};
    int result = call(session, VIDIOC_DQBUF, &buffer);
    if (result < 0)
        return result;
    if (buffer.index >= queue->count || buffer.index >= QUEUE_BITS ||
        !(queue->queued & (UINTMAX_C(1) << buffer.index)) ||
        plane.data_offset > plane.bytesused ||
        plane.bytesused > queue->format.plane_fmt[0].sizeimage) {
        session->phase = VIDC_FAILED;
        return -EPROTO;
    }

    queue->queued &= ~(UINTMAX_C(1) << buffer.index);
    *output = (struct vidc_buffer) {
        .index = buffer.index, .data_offset = plane.data_offset, .bytes_used = plane.bytesused,
        .flags = buffer.flags, .timestamp = buffer.timestamp,
    };
    if (port == VIDC_CAPTURE && (buffer.flags & V4L2_BUF_FLAG_LAST)) {
        if (session->phase == VIDC_WAIT_LAST)
            session->phase = VIDC_RECONFIGURE;
        else if (session->draining)
            session->phase = VIDC_DRAINED;
        else {
            session->phase = VIDC_FAILED;
            return -EPROTO;
        }
    }
    return 0;
}

static int release_queue(struct vidc_session *session, enum vidc_port port)
{
    struct vidc_queue *queue = &session->queues[port];
    if (queue->streaming) {
        enum v4l2_buf_type type = queue_type(port);
        int result = call(session, VIDIOC_STREAMOFF, &type);
        if (result < 0)
            return result;
        queue->streaming = false;
    }
    return queue->allocated ? request_buffers(session, port, 0) : 0;
}

int vidc_prepare_capture(struct vidc_session *session)
{
    if (session->encoder || session->phase != VIDC_RECONFIGURE)
        return -EINVAL;
    int result = release_queue(session, VIDC_CAPTURE);
    if (result < 0)
        goto failed;

    struct v4l2_selection selection = {.type = V4L2_BUF_TYPE_VIDEO_CAPTURE,
                                       .target = V4L2_SEL_TGT_COMPOSE};
    struct v4l2_format format = {.type = V4L2_BUF_TYPE_VIDEO_OUTPUT_MPLANE};
    result = call(session, VIDIOC_G_FMT, &format);
    if (!result)
        result = call(session, VIDIOC_G_SELECTION, &selection);
    if (result < 0)
        goto failed;

    // Accept progressive linear NV12 only. Chroma samples are shared across
    // neighboring rows and columns, so an odd crop origin needs resampling.
    struct v4l2_rect visible = selection.r;
    const struct v4l2_pix_format_mplane *coded = &format.fmt.pix_mp;
    if (visible.left < 0 || visible.top < 0 || ((visible.left | visible.top) & 1) ||
        !visible.width || !visible.height ||
        (uint64_t)visible.left + visible.width > coded->width ||
        (uint64_t)visible.top + visible.height > coded->height) {
        result = -ENOTSUP;
        goto failed;
    }

    result = select_format(session, VIDC_CAPTURE, V4L2_PIX_FMT_NV12, coded->width, coded->height);
    if (result < 0)
        goto failed;
    session->visible = visible;
    session->phase = VIDC_RUNNING;
    return 0;

failed:
    session->phase = VIDC_FAILED;
    return result;
}

static int command(struct vidc_session *session, bool start)
{
    if (session->encoder) {
        struct v4l2_encoder_cmd enc = {.cmd = start ? V4L2_ENC_CMD_START : V4L2_ENC_CMD_STOP};
        return call(session, VIDIOC_ENCODER_CMD, &enc);
    }
    struct v4l2_decoder_cmd dec = {.cmd = start ? V4L2_DEC_CMD_START : V4L2_DEC_CMD_STOP};
    return call(session, VIDIOC_DECODER_CMD, &dec);
}

int vidc_drain(struct vidc_session *session)
{
    if (session->draining)
        return 0;
    if (session->phase != VIDC_RUNNING || !session->queues[VIDC_CAPTURE].streaming ||
        !session->queues[VIDC_OUTPUT].streaming)
        return -EAGAIN;
    int result = command(session, false);
    if (!result)
        session->draining = true;
    return result;
}

int vidc_resume(struct vidc_session *session)
{
    if (session->phase != VIDC_DRAINED)
        return -EINVAL;
    int result = command(session, true);
    if (!result) {
        session->phase = VIDC_RUNNING;
        session->draining = false;
    }
    return result;
}

int vidc_flush(struct vidc_session *session)
{
    int capture = release_queue(session, VIDC_CAPTURE);
    int output = release_queue(session, VIDC_OUTPUT);
    if (capture < 0 || output < 0) {
        session->phase = VIDC_FAILED;
        return capture < 0 ? capture : output;
    }

    if (!session->encoder && session->phase != VIDC_IDLE) {
        // Ignore source changes from discarded input.
        int result;
        struct v4l2_event event;
        while (!(result = call(session, VIDIOC_DQEVENT, &event)))
            ;
        if (result != -EAGAIN) {
            session->phase = VIDC_FAILED;
            return result;
        }
    }
    memset(session->queues, 0, sizeof session->queues);
    session->phase = VIDC_IDLE;
    session->draining = false;
    return 0;
}
