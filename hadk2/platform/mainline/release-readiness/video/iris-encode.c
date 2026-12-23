#include <errno.h>
#include <fcntl.h>
#include <linux/videodev2.h>
#include <poll.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <unistd.h>

#define ARRAY_SIZE(a) (sizeof(a)/sizeof((a)[0]))
#define CHECK(e) do { if (!(e)) { fprintf(stderr, "%s:%d: %s failed, errno=%d (%s)\n", __func__, __LINE__, #e, errno, strerror(errno)); return 1; } } while (0)

static const enum v4l2_buf_type output = V4L2_BUF_TYPE_VIDEO_OUTPUT_MPLANE;
static const enum v4l2_buf_type capture = V4L2_BUF_TYPE_VIDEO_CAPTURE_MPLANE;

struct queue {
    enum v4l2_buf_type type;
    size_t count;
    struct { void *ptr; size_t length; } buffers[32];
};

static int init_buffer(struct v4l2_buffer *buffer, struct v4l2_plane *plane, enum v4l2_buf_type type, unsigned index)
{
    *plane = (struct v4l2_plane) {0};
    *buffer = (struct v4l2_buffer) {
        .type=type, .memory=V4L2_MEMORY_MMAP, .index=index, .length=1, .m.planes=plane,
    };
    return 0;
}

static int init_queue(int fd, struct queue *queue, size_t count)
{
    struct v4l2_requestbuffers req={.count=count,.type=queue->type,.memory=V4L2_MEMORY_MMAP};
    CHECK(ioctl(fd, VIDIOC_REQBUFS, &req)==0);
    CHECK(req.count>0 && req.count<=ARRAY_SIZE(queue->buffers));
    queue->count=req.count;
    for (unsigned i=0;i<req.count;i++) {
        struct v4l2_buffer buf;
        struct v4l2_plane plane;
        init_buffer(&buf,&plane,queue->type,i);
        CHECK(ioctl(fd, VIDIOC_QUERYBUF, &buf)==0);
        CHECK(buf.length==1);
        queue->buffers[i].length=plane.length;
        queue->buffers[i].ptr=mmap(NULL,plane.length,PROT_READ|PROT_WRITE,MAP_SHARED,fd,plane.m.mem_offset);
        CHECK(queue->buffers[i].ptr!=MAP_FAILED);
    }
    return 0;
}

#include <time.h>

enum { width = 320, height = 240, frame_count = 8 };

static int queue_frame(int fd, struct queue *queue, unsigned index, unsigned frame,
                       unsigned stride, unsigned rows, unsigned bytes)
{
    CHECK(index < queue->count && bytes <= queue->buffers[index].length);
    uint8_t *image = queue->buffers[index].ptr;
    memset(image, 128, bytes);
    for (unsigned y = 0; y < rows; y++) {
        for (unsigned x = 0; x < stride; x++) {
            bool light = ((x >= width / 2) ^ (y >= height / 2)) ^ (frame & 1);
            image[y * stride + x] = light ? 207 : 45;
        }
    }
    struct v4l2_buffer buf;
    struct v4l2_plane plane;
    init_buffer(&buf, &plane, queue->type, index);
    buf.timestamp.tv_usec = frame * 41666;
    plane.bytesused = bytes;
    plane.length = queue->buffers[index].length;
    CHECK(ioctl(fd, VIDIOC_QBUF, &buf) == 0);
    return 0;
}

static int queue_capture(int fd, struct queue *queue, unsigned index)
{
    CHECK(index < queue->count);
    struct v4l2_buffer buf;
    struct v4l2_plane plane;
    init_buffer(&buf, &plane, queue->type, index);
    plane.length = queue->buffers[index].length;
    CHECK(ioctl(fd, VIDIOC_QBUF, &buf) == 0);
    return 0;
}

static bool h264_vcl(const uint8_t *data, size_t bytes)
{
    for (size_t i = 0; i + 3 < bytes; i++) {
        if (data[i] || data[i+1] || data[i+2] != 1) continue;
        unsigned type = data[i+3] & 31;
        if (type == 1 || type == 5) return true;
    }
    return false;
}

static int save_packet(const uint8_t *data, uint32_t bytes)
{
    uint8_t len[] = { bytes, bytes >> 8, bytes >> 16, bytes >> 24 };
    CHECK(fwrite(len, 1, sizeof(len), stdout) == sizeof(len));
    CHECK(fwrite(data, 1, bytes, stdout) == bytes);
    return 0;
}

int main(int argc, char **argv)
{
    if (argc != 2 || strcmp(argv[1],"/dev/video1")) return 2;
    int fd = open(argv[1], O_RDWR | O_NONBLOCK | O_CLOEXEC);
    CHECK(fd >= 0);
    struct v4l2_capability cap = {0};
    CHECK(ioctl(fd, VIDIOC_QUERYCAP, &cap) == 0);
    CHECK(strcmp((char *)cap.driver, "iris_driver") == 0);
    CHECK(strstr((char *)cap.card, "Encoder") != NULL);
    struct v4l2_control ctrl = {.id = V4L2_CID_MPEG_VIDEO_BITRATE, .value = 1500000};
    if (ioctl(fd, VIDIOC_S_CTRL, &ctrl) != 0) fprintf(stderr, "Iris bitrate uses driver default\n");
    struct v4l2_format compressed = {
        .type = capture, .fmt.pix_mp = {.pixelformat = V4L2_PIX_FMT_H264,
                                       .width = width, .height = height, .num_planes = 1},
    };
    CHECK(ioctl(fd, VIDIOC_S_FMT, &compressed) == 0);
    CHECK(compressed.fmt.pix_mp.pixelformat == V4L2_PIX_FMT_H264);
    struct v4l2_format raw = {
        .type = output, .fmt.pix_mp = {.pixelformat = V4L2_PIX_FMT_NV12,
                                      .width = width, .height = height, .num_planes = 1},
    };
    CHECK(ioctl(fd, VIDIOC_S_FMT, &raw) == 0);
    CHECK(raw.fmt.pix_mp.pixelformat == V4L2_PIX_FMT_NV12);
    CHECK(raw.fmt.pix_mp.num_planes == 1);
    unsigned stride = raw.fmt.pix_mp.plane_fmt[0].bytesperline;
    unsigned rows = (raw.fmt.pix_mp.height + 31) & ~31U;
    unsigned bytes = raw.fmt.pix_mp.plane_fmt[0].sizeimage;
    CHECK(stride >= width && stride <= 4096 && rows >= height && rows <= 2048);
    CHECK(bytes >= stride * rows && bytes <= 4U * 1024 * 1024);
    fprintf(stderr, "marble_iris_encoder_formats|input=NV12|output=H264|stride=%u|rows=%u|size=%u\n",
            stride, rows, bytes);

    CHECK(ioctl(fd, VIDIOC_S_FMT, &compressed) == 0);
    fprintf(stderr, "marble_iris_encoder_capture_size=%u\n", compressed.fmt.pix_mp.plane_fmt[0].sizeimage);
    struct queue in = {.type = output}, out = {.type = capture};
    CHECK(init_queue(fd, &in, 6) == 0);
    CHECK(init_queue(fd, &out, 6) == 0);
    unsigned queued = 0, consumed = 0, received = 0;
    for (unsigned i = 0; i < out.count; i++) CHECK(queue_capture(fd, &out, i) == 0);
    while (queued < in.count && queued < frame_count) {
        CHECK(queue_frame(fd, &in, queued, queued, stride, rows, bytes) == 0);
        queued++;
    }
    CHECK(ioctl(fd, VIDIOC_STREAMON, &capture) == 0);
    CHECK(ioctl(fd, VIDIOC_STREAMON, &output) == 0);

    bool stopped = false;
    uint8_t packet[65536];
    unsigned used = 0;
    struct timespec start, now;
    CHECK(clock_gettime(CLOCK_MONOTONIC, &start) == 0);
    while (received < frame_count) {
        bool activity = false;
        struct v4l2_buffer buf;
        struct v4l2_plane plane;
        init_buffer(&buf, &plane, output, 0);
        if (ioctl(fd, VIDIOC_DQBUF, &buf) == 0) {
            CHECK(!(buf.flags & V4L2_BUF_FLAG_ERROR));
            consumed++;
            if (queued < frame_count) {
                CHECK(queue_frame(fd, &in, buf.index, queued, stride, rows, bytes) == 0);
                queued++;
            }
            activity = true;
        } else CHECK(errno == EAGAIN);
        if (consumed == frame_count && !stopped) {
            struct v4l2_encoder_cmd stop = {.cmd = V4L2_ENC_CMD_STOP};
            CHECK(ioctl(fd, VIDIOC_ENCODER_CMD, &stop) == 0);
            stopped = true;
        }

        init_buffer(&buf, &plane, capture, 0);
        if (ioctl(fd, VIDIOC_DQBUF, &buf) == 0) {
            CHECK(buf.index < out.count && !(buf.flags & V4L2_BUF_FLAG_ERROR));
            CHECK(plane.bytesused >= plane.data_offset && plane.bytesused <= out.buffers[buf.index].length);
            size_t payload = plane.bytesused - plane.data_offset;
            if (payload) {
                const uint8_t *data = (const uint8_t *)out.buffers[buf.index].ptr + plane.data_offset;
                CHECK(payload <= sizeof(packet) - used);
                memcpy(packet + used, data, payload);
                used += payload;
                if (h264_vcl(data, payload)) {
                    CHECK(save_packet(packet, used) == 0);
                    fprintf(stderr, "marble_iris_encoded_frame|number=%u|bytes=%u\n", received, used);
                    received++;
                    used = 0;
                }
            }
            CHECK(!(buf.flags & V4L2_BUF_FLAG_LAST) || received == frame_count);
            if (received < frame_count) CHECK(queue_capture(fd, &out, buf.index) == 0);
            activity = true;
        } else CHECK(errno == EAGAIN);
        CHECK(clock_gettime(CLOCK_MONOTONIC, &now) == 0);
        CHECK(now.tv_sec - start.tv_sec < 16);
        if (!activity) {
            struct pollfd wait = {.fd = fd, .events = POLLIN | POLLOUT};
            CHECK(poll(&wait, 1, 50) >= 0);
            usleep(1000);
        }
    }
    CHECK(fflush(stdout) == 0);
    close(fd);
    fprintf(stderr, "marble_iris_encoder=ready|format=H264|frames=%u\n", received);
    return 0;
}
