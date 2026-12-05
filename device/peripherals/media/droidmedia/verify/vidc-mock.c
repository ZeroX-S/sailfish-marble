// SPDX-License-Identifier: MIT
#include "vidc.h"
#include "dmabuf.h"

#include <assert.h>
#include <errno.h>
#include <stdio.h>
#include <string.h>

#define OUT V4L2_BUF_TYPE_VIDEO_OUTPUT_MPLANE
#define CAP V4L2_BUF_TYPE_VIDEO_CAPTURE_MPLANE
#define END V4L2_BUF_FLAG_LAST
#define QUEUE_CAPACITY 65536

struct expected {
    unsigned long request;
    unsigned int type;
    unsigned int value;
    unsigned int flags;
};

struct mock {
    const struct expected *calls;
    size_t length;
    size_t pos;
    bool encoder;
    bool ubwc_only;
};

// Each ioctl expects the exact ordering of the Qualcomm multi-planar
// queues. The driver accepts only imported DMA-BUFs and increases REQBUFS
// to a firmware-specified minimum count.
static int mock_ioctl(void *driver, unsigned long request, void *arg)
{
    struct mock *mock = driver;
    assert(mock->pos < mock->length);
    struct expected expected = mock->calls[mock->pos++];
    if (request != expected.request)
        fprintf(stderr, "ioctl %zu received %#lx expected %#lx\n",
                mock->pos, request, expected.request);
    assert(request == expected.request);

    switch (request) {
    case VIDIOC_QUERYCAP: {
        struct v4l2_capability *caps = arg;
        strcpy((char *)caps->card, mock->encoder ? "msm_vidc_encoder" : "msm_vidc_decoder");
        caps->capabilities = V4L2_CAP_DEVICE_CAPS;
        caps->device_caps = V4L2_CAP_STREAMING | V4L2_CAP_VIDEO_OUTPUT_MPLANE |
                            V4L2_CAP_VIDEO_CAPTURE_MPLANE;
        break;
    }
    case VIDIOC_SUBSCRIBE_EVENT:
        assert(((struct v4l2_event_subscription *)arg)->type == V4L2_EVENT_SOURCE_CHANGE);
        break;
    case VIDIOC_S_FMT: {
        struct v4l2_format *fmt = arg;
        assert(fmt->type == expected.type);
        assert(fmt->fmt.pix_mp.pixelformat == expected.value);
        if (expected.value == V4L2_PIX_FMT_NV12) {
            if (mock->ubwc_only)
                fmt->fmt.pix_mp.pixelformat = v4l2_fourcc('Q', '1', '2', '8');
            fmt->fmt.pix_mp.width = 256;
            fmt->fmt.pix_mp.height = 160;
            fmt->fmt.pix_mp.plane_fmt[0].bytesperline = 256;
        }
        fmt->fmt.pix_mp.num_planes = 1;
        fmt->fmt.pix_mp.plane_fmt[0].sizeimage = QUEUE_CAPACITY;
        break;
    }
    case VIDIOC_G_FMT: {
        struct v4l2_format *fmt = arg;
        assert(fmt->type == OUT);
        fmt->fmt.pix_mp.width = 192;
        fmt->fmt.pix_mp.height = 144;
        break;
    }
    case VIDIOC_G_SELECTION: {
        struct v4l2_selection *selection = arg;
        assert(selection->type == V4L2_BUF_TYPE_VIDEO_CAPTURE);
        assert(selection->target == V4L2_SEL_TGT_COMPOSE);
        selection->r = (struct v4l2_rect){.left = 2, .top = 4, .width = 176, .height = 128};
        break;
    }
    case VIDIOC_REQBUFS: {
        struct v4l2_requestbuffers *req = arg;
        assert(req->type == expected.type && req->count == expected.value);
        assert(req->memory == V4L2_MEMORY_DMABUF);
        if (req->count)
            req->count = 6;
        break;
    }
    case VIDIOC_QBUF: {
        struct v4l2_buffer *buffer = arg;
        assert(buffer->type == expected.type && buffer->index == expected.value);
        assert(buffer->memory == V4L2_MEMORY_DMABUF && buffer->length == 1);
        assert(buffer->m.planes[0].m.fd == 7 && buffer->m.planes[0].length == QUEUE_CAPACITY);
        if (buffer->type == OUT)
            assert(buffer->m.planes[0].bytesused && buffer->timestamp.tv_usec == 129);
        else
            assert(!buffer->m.planes[0].bytesused);
        break;
    }
    case VIDIOC_DQBUF: {
        struct v4l2_buffer *buffer = arg;
        assert(buffer->type == expected.type);
        assert(buffer->memory == V4L2_MEMORY_DMABUF && buffer->length == 1);
        buffer->index = expected.value;
        buffer->flags = expected.flags;
        buffer->m.planes[0].bytesused = expected.flags & END ? 0 : 64;
        buffer->timestamp.tv_usec = 129;
        break;
    }
    case VIDIOC_STREAMON:
    case VIDIOC_STREAMOFF:
        assert(*(enum v4l2_buf_type *)arg == expected.type);
        break;
    case VIDIOC_DQEVENT: {
        struct v4l2_event *event = arg;
        if (!expected.value)
            return -EAGAIN;
        event->type = V4L2_EVENT_SOURCE_CHANGE;
        event->u.src_change.changes = V4L2_EVENT_SRC_CH_RESOLUTION;
        break;
    }
    case VIDIOC_DECODER_CMD:
        assert(((struct v4l2_decoder_cmd *)arg)->cmd == expected.value);
        break;
    case VIDIOC_ENCODER_CMD:
        assert(((struct v4l2_encoder_cmd *)arg)->cmd == expected.value);
        break;
    default:
        assert(0);
    }
    return 0;
}

static void queue_output(struct vidc_session *s)
{
    assert(!vidc_allocate(s, VIDC_OUTPUT, 4));
    assert(s->queues[VIDC_OUTPUT].count == 6);
    assert(vidc_enqueue(s, VIDC_OUTPUT, 0, 7, 0, (struct timeval){0}) == -EINVAL);
    assert(!vidc_enqueue(s, VIDC_OUTPUT, 0, 7, 32, (struct timeval){.tv_usec = 129}));
    assert(vidc_enqueue(s, VIDC_OUTPUT, 0, 7, 32, (struct timeval){0}) == -EBUSY);
    assert(!vidc_stream_on(s, VIDC_OUTPUT));
}

static void queue_capture(struct vidc_session *s)
{
    assert(!vidc_allocate(s, VIDC_CAPTURE, 4));
    assert(!vidc_enqueue(s, VIDC_CAPTURE, 0, 7, 0, (struct timeval){0}));
    assert(!vidc_stream_on(s, VIDC_CAPTURE));
}

static void decode(uint32_t codec)
{
    const struct expected calls[] = {
        {VIDIOC_QUERYCAP}, {VIDIOC_SUBSCRIBE_EVENT}, {VIDIOC_S_FMT, OUT, codec},
        {VIDIOC_REQBUFS, OUT, 4}, {VIDIOC_QBUF, OUT}, {VIDIOC_STREAMON, OUT},
        {VIDIOC_DQEVENT, 0, 1}, {VIDIOC_G_FMT}, {VIDIOC_G_SELECTION},
        {VIDIOC_S_FMT, CAP, V4L2_PIX_FMT_NV12},
        {VIDIOC_REQBUFS, CAP, 4}, {VIDIOC_QBUF, CAP}, {VIDIOC_STREAMON, CAP},
        {VIDIOC_DQBUF, OUT}, {VIDIOC_DQBUF, CAP},
        {VIDIOC_QBUF, CAP}, {VIDIOC_DQEVENT, 0, 1}, {VIDIOC_DQBUF, CAP, 0, END},
        {VIDIOC_STREAMOFF, CAP}, {VIDIOC_REQBUFS, CAP}, {VIDIOC_G_FMT}, {VIDIOC_G_SELECTION},
        {VIDIOC_S_FMT, CAP, V4L2_PIX_FMT_NV12},
        {VIDIOC_REQBUFS, CAP, 4}, {VIDIOC_QBUF, CAP}, {VIDIOC_STREAMON, CAP},
        {VIDIOC_DECODER_CMD, 0, V4L2_DEC_CMD_STOP}, {VIDIOC_DQBUF, CAP, 0, END},
        {VIDIOC_DECODER_CMD, 0, V4L2_DEC_CMD_START},
        {VIDIOC_STREAMOFF, CAP}, {VIDIOC_REQBUFS, CAP},
        {VIDIOC_STREAMOFF, OUT}, {VIDIOC_REQBUFS, OUT},
        {VIDIOC_DQEVENT, 0, 1}, {VIDIOC_DQEVENT},
        {VIDIOC_QUERYCAP}, {VIDIOC_SUBSCRIBE_EVENT}, {VIDIOC_S_FMT, OUT, codec},
        {VIDIOC_DQEVENT},
    };
    struct mock driver = {.calls = calls, .length = sizeof calls / sizeof *calls};
    struct vidc_session s = {.driver_ioctl = mock_ioctl, .driver = &driver};
    struct vidc_buffer b;
    assert(!vidc_configure(&s, false, codec, 176, 128));
    queue_output(&s);
    assert(vidc_drain(&s) == -EAGAIN);
    assert(!vidc_event(&s) && s.phase == VIDC_RECONFIGURE);
    assert(!vidc_prepare_capture(&s));
    assert(s.visible.left == 2 && s.visible.top == 4 && s.visible.width == 176);
    assert(s.queues[VIDC_CAPTURE].format.plane_fmt[0].bytesperline == 256);
    queue_capture(&s);
    assert(!vidc_dequeue(&s, VIDC_OUTPUT, &b) && b.index == 0);
    assert(!vidc_dequeue(&s, VIDC_CAPTURE, &b) && b.bytes_used == 64 &&
           b.timestamp.tv_usec == 129);
    assert(!vidc_enqueue(&s, VIDC_CAPTURE, b.index, 7, 0, (struct timeval){0}));
    assert(!vidc_event(&s) && s.phase == VIDC_WAIT_LAST);
    assert(vidc_prepare_capture(&s) == -EINVAL);
    assert(!vidc_dequeue(&s, VIDC_CAPTURE, &b) && s.phase == VIDC_RECONFIGURE);
    assert(!vidc_prepare_capture(&s));
    queue_capture(&s);
    assert(!vidc_drain(&s) && !vidc_drain(&s));
    assert(vidc_enqueue(&s, VIDC_OUTPUT, 0, 7, 32, (struct timeval){0}) == -EPIPE);
    assert(!vidc_dequeue(&s, VIDC_CAPTURE, &b) && s.phase == VIDC_DRAINED);
    assert(!vidc_resume(&s) && !s.draining);
    assert(!vidc_flush(&s) && s.phase == VIDC_IDLE);
    assert(!vidc_configure(&s, false, codec, 176, 128));
    assert(!vidc_flush(&s));
    assert(driver.pos == driver.length);
    printf("vidc_decoder_mock=passed|fourcc=%.4s|source_change=2|drain=1|seek=1\n",
           (const char *)&codec);
}

static void encode(void)
{
    const struct expected calls[] = {
        {VIDIOC_QUERYCAP}, {VIDIOC_S_FMT, CAP, V4L2_PIX_FMT_H264},
        {VIDIOC_S_FMT, OUT, V4L2_PIX_FMT_NV12},
        {VIDIOC_REQBUFS, CAP, 4}, {VIDIOC_QBUF, CAP}, {VIDIOC_STREAMON, CAP},
        {VIDIOC_REQBUFS, OUT, 4}, {VIDIOC_QBUF, OUT}, {VIDIOC_STREAMON, OUT},
        {VIDIOC_ENCODER_CMD, 0, V4L2_ENC_CMD_STOP}, {VIDIOC_DQBUF, CAP, 0, END},
        {VIDIOC_STREAMOFF, CAP}, {VIDIOC_REQBUFS, CAP},
        {VIDIOC_STREAMOFF, OUT}, {VIDIOC_REQBUFS, OUT},
    };
    struct mock driver = {.calls = calls, .length = sizeof calls / sizeof *calls, .encoder = true};
    struct vidc_session s = {.driver_ioctl = mock_ioctl, .driver = &driver};
    struct vidc_buffer b;
    assert(!vidc_configure(&s, true, V4L2_PIX_FMT_H264, 176, 128));
    queue_capture(&s);
    queue_output(&s);
    assert(!vidc_drain(&s));
    assert(!vidc_dequeue(&s, VIDC_CAPTURE, &b) && s.phase == VIDC_DRAINED);
    assert(!vidc_flush(&s));
    assert(driver.pos == driver.length);
    puts("vidc_encoder_control_mock=passed|fourcc=H264|drain=1");
}

static void reject_ubwc(void)
{
    const struct expected calls[] = {
        {VIDIOC_QUERYCAP}, {VIDIOC_SUBSCRIBE_EVENT}, {VIDIOC_S_FMT, OUT, V4L2_PIX_FMT_H264},
        {VIDIOC_REQBUFS, OUT, 4}, {VIDIOC_QBUF, OUT}, {VIDIOC_STREAMON, OUT},
        {VIDIOC_DQEVENT, 0, 1}, {VIDIOC_G_FMT}, {VIDIOC_G_SELECTION},
        {VIDIOC_S_FMT, CAP, V4L2_PIX_FMT_NV12},
    };
    struct mock driver = {.calls = calls, .length = sizeof calls / sizeof *calls, .ubwc_only = true};
    struct vidc_session s = {.driver_ioctl = mock_ioctl, .driver = &driver};
    assert(!vidc_configure(&s, false, V4L2_PIX_FMT_H264, 176, 128));
    queue_output(&s);
    assert(!vidc_event(&s));
    assert(vidc_prepare_capture(&s) == -ENOTSUP && s.phase == VIDC_FAILED);
    assert(driver.pos == driver.length);
    puts("vidc_ubwc_rejection_mock=passed");
}

static void copy_nv12(void)
{
    const struct v4l2_pix_format_mplane format = {
        .pixelformat = V4L2_PIX_FMT_NV12, .width = 8, .height = 4, .num_planes = 1,
        .plane_fmt = {{.bytesperline = 8, .sizeimage = 48}},
    };
    struct v4l2_rect crop = {.left = 2, .top = 2, .width = 4, .height = 2};
    uint8_t source[48];
    for (size_t i = 0; i < sizeof source; i++)
        source[i] = (uint8_t)i;
    uint8_t dest[12];
    const uint8_t expected[] = {18, 19, 20, 21, 26, 27, 28, 29, 42, 43, 44, 45};
    assert(!vidc_copy_nv12(&format, &crop, source, sizeof source, dest, sizeof dest));
    assert(!memcmp(dest, expected, sizeof dest));
    assert(vidc_copy_nv12(&format, &crop, source, 45, dest, sizeof dest) == -ENOSPC);
    assert(vidc_copy_nv12(&format, &crop, source, sizeof source, dest, 11) == -ENOSPC);
    crop.left = 1;
    assert(vidc_copy_nv12(&format, &crop, source, sizeof source, dest, sizeof dest) == -EINVAL);
    puts("vidc_nv12_crop_mock=passed|planes=2|padding=removed");
}

int main(void)
{
    decode(V4L2_PIX_FMT_H264);
    decode(V4L2_PIX_FMT_HEVC);
    decode(V4L2_PIX_FMT_VP9);
    encode();
    reject_ubwc();
    copy_nv12();
    return 0;
}
