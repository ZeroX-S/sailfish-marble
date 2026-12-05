// SPDX-License-Identifier: MIT
#define _GNU_SOURCE
#include "wire.h"

#include <assert.h>
#include <errno.h>
#include <fcntl.h>
#include <linux/dma-buf.h>
#include <linux/dma-heap.h>
#include <linux/videodev2.h>
#include <stdbool.h>
#include <stdarg.h>
#include <stddef.h>
#include <stdint.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>

enum { OUTPUT, CAPTURE, N = 6, YSIZE = 256 * 160, FRAME_SIZE = YSIZE * 3 / 2 };
struct mock_queue {
    uint32_t fourcc;
    int slots[N];
    uint32_t queued;
    bool streaming;
};
static struct mock_queue queues[2];
static bool encoder, source, source_delivered, drain;
static int device = -1, heap = -1, pending;
static struct timeval timestamp;

int __real_open(const char *, int, ...);
int __real_ioctl(int, unsigned long, ...);

int __wrap_open(const char *path, int flags, ...)
{
    if (!strcmp(path, "/dev/video32") || !strcmp(path, "/dev/video33")) {
        encoder = !strcmp(path, "/dev/video33");
        return device = memfd_create("video-mock", MFD_CLOEXEC);
    }
    if (!strcmp(path, "/dev/dma_heap/qcom,system"))
        return heap = memfd_create("heap-mock", MFD_CLOEXEC);
    assert(!(flags & O_CREAT));
    return __real_open(path, flags);
}

static int error(int value)
{
    errno = value;
    return -1;
}

static struct mock_queue *queue(unsigned int type)
{
    assert(type == V4L2_BUF_TYPE_VIDEO_OUTPUT_MPLANE || type == V4L2_BUF_TYPE_VIDEO_CAPTURE_MPLANE);
    return &queues[type == V4L2_BUF_TYPE_VIDEO_CAPTURE_MPLANE];
}

static int transfer(unsigned long req, struct v4l2_buffer *buffer)
{
    struct mock_queue *q = queue(buffer->type);
    assert(buffer->memory == V4L2_MEMORY_DMABUF && buffer->length == 1);
    if (req == VIDIOC_QBUF) {
        assert(buffer->index < N && buffer->m.planes[0].m.fd > 0);
        assert(!(q->queued & (UINT32_C(1) << buffer->index)));
        q->queued |= UINT32_C(1) << buffer->index;
        q->slots[buffer->index] = buffer->m.planes[0].m.fd;
        if (q == &queues[OUTPUT]) {
            assert(buffer->m.planes[0].bytesused);
            timestamp = buffer->timestamp;
            pending++;
            source = !encoder && !source_delivered;
        }
        return 0;
    }
    if (!q->queued || (q == &queues[CAPTURE] && !pending && !drain))
        return error(EAGAIN);
    buffer->index = (unsigned int)__builtin_ctz(q->queued);
    q->queued &= ~(UINT32_C(1) << buffer->index);
    buffer->timestamp = timestamp;
    if (q == &queues[CAPTURE]) {
        if (pending == 0) {
            buffer->m.planes[0].bytesused = 0;
            buffer->flags = V4L2_BUF_FLAG_LAST;
            drain = false;
            return 0;
        }
        pending--;
        if (encoder) {
            const unsigned char packet[] = {0, 0, 0, 1, 0x65, 0xaa, 0x23};
            assert(pwrite(q->slots[buffer->index], packet, sizeof packet, 0) == sizeof packet);
            buffer->m.planes[0].bytesused = sizeof packet;
            buffer->flags = V4L2_BUF_FLAG_KEYFRAME;
        } else {
            unsigned char frame[FRAME_SIZE];
            memset(frame, 31, YSIZE);
            for (unsigned int i = YSIZE; i < sizeof frame; i += 2) {
                frame[i] = 77;
                frame[i + 1] = 131;
            }
            assert(pwrite(q->slots[buffer->index], frame, sizeof frame, 0) == sizeof frame);
            buffer->m.planes[0].bytesused = sizeof frame;
        }
    }
    return 0;
}

int __wrap_ioctl(int fd, unsigned long req, ...)
{
    va_list args;
    va_start(args, req);
    void *arg = va_arg(args, void *);
    va_end(args);
    if (fd == heap && req == DMA_HEAP_IOCTL_ALLOC) {
        struct dma_heap_allocation_data *allocation = arg;
        int buffer = memfd_create("fake-dmabuf", MFD_CLOEXEC);
        if (buffer < 0)
            return -1;
        if (ftruncate(buffer, allocation->len) < 0) {
            close(buffer);
            return -1;
        }
        allocation->fd = buffer;
        return 0;
    }
    if (req == DMA_BUF_IOCTL_SYNC)
        return 0;
    if (fd != device)
        return __real_ioctl(fd, req, arg);

    switch (req) {
    case VIDIOC_QUERYCAP: {
        struct v4l2_capability *caps = arg;
        strcpy((char *)caps->card, encoder ? "msm_vidc_encoder" : "msm_vidc_decoder");
        caps->capabilities = V4L2_CAP_DEVICE_CAPS;
        caps->device_caps = V4L2_CAP_STREAMING | V4L2_CAP_VIDEO_CAPTURE_MPLANE | V4L2_CAP_VIDEO_OUTPUT_MPLANE;
        return 0;
    }
    case VIDIOC_SUBSCRIBE_EVENT:
        assert(!encoder && ((struct v4l2_event_subscription *)arg)->type == V4L2_EVENT_SOURCE_CHANGE);
        return 0;
    case VIDIOC_S_FMT: {
        struct v4l2_format *format = arg;
        struct mock_queue *q = queue(format->type);
        q->fourcc = format->fmt.pix_mp.pixelformat;
        if (q->fourcc == V4L2_PIX_FMT_NV12) {
            assert(encoder || source_delivered);
            format->fmt.pix_mp.width = 256;
            format->fmt.pix_mp.height = 160;
            format->fmt.pix_mp.plane_fmt[0].bytesperline = 256;
            format->fmt.pix_mp.plane_fmt[0].sizeimage = FRAME_SIZE;
        } else {
            assert(q->fourcc == V4L2_PIX_FMT_H264 || q->fourcc == V4L2_PIX_FMT_HEVC || q->fourcc == V4L2_PIX_FMT_VP9);
            format->fmt.pix_mp.plane_fmt[0].sizeimage = 65536;
        }
        return 0;
    }
    case VIDIOC_REQBUFS: {
        struct v4l2_requestbuffers *buffers = arg;
        assert(buffers->memory == V4L2_MEMORY_DMABUF);
        if (buffers->count) {
            buffers->count = N;
        } else {
            queue(buffers->type)->queued = 0;
        }
        return 0;
    }
    case VIDIOC_STREAMON:
    case VIDIOC_STREAMOFF: {
        struct mock_queue *q = queue(*(unsigned int *)arg);
        assert(req != VIDIOC_STREAMON || q->queued);
        q->streaming = req == VIDIOC_STREAMON;
        return 0;
    }
    case VIDIOC_G_FMT: {
        struct v4l2_format *format = arg;
        assert(!encoder && source_delivered && queue(format->type) == &queues[OUTPUT]);
        format->fmt.pix_mp.width = 176;
        format->fmt.pix_mp.height = 144;
        return 0;
    }
    case VIDIOC_G_SELECTION: {
        struct v4l2_selection *selection = arg;
        assert(source_delivered && selection->target == V4L2_SEL_TGT_COMPOSE);
        selection->r = (struct v4l2_rect){.width = 176, .height = 144};
        return 0;
    }
    case VIDIOC_DQEVENT:
        if (!source)
            return error(EAGAIN);
        source = false;
        source_delivered = true;
        ((struct v4l2_event *)arg)->type = V4L2_EVENT_SOURCE_CHANGE;
        ((struct v4l2_event *)arg)->u.src_change.changes = V4L2_EVENT_SRC_CH_RESOLUTION;
        return 0;
    case VIDIOC_QBUF:
    case VIDIOC_DQBUF:
        return transfer(req, arg);
    case VIDIOC_DECODER_CMD:
        assert(((struct v4l2_decoder_cmd *)arg)->cmd == V4L2_DEC_CMD_STOP);
        drain = true;
        return 0;
    case VIDIOC_ENCODER_CMD:
        assert(((struct v4l2_encoder_cmd *)arg)->cmd == V4L2_ENC_CMD_STOP);
        drain = true;
        return 0;
    case VIDIOC_S_CTRL:
    case VIDIOC_S_PARM:
        assert(encoder);
        return 0;
    default:
        assert(false);
        return error(EINVAL);
    }
}
