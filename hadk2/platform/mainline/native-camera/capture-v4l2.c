#define _GNU_SOURCE
#include "capture-source.h"

#include <errno.h>
#include <fcntl.h>
#include <linux/videodev2.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>

enum { REQUESTED_BUFFERS = 4, MAX_BUFFERS = 16 };
static const enum v4l2_buf_type capture_type = V4L2_BUF_TYPE_VIDEO_CAPTURE_MPLANE;

struct mapped_buffer {
    void *address;
    size_t length;
};

struct marble_camera_source {
    int fd;
    int held;
    bool streaming;
    unsigned width, height, stride, buffers;
    struct mapped_buffer map[MAX_BUFFERS];
};

static int camera_ioctl(int fd, unsigned long request, void *argument)
{
    int ret;
    do ret = ioctl(fd, request, argument); while (ret < 0 && errno == EINTR);
    return ret;
}

static struct v4l2_buffer capture_buffer(unsigned i, struct v4l2_plane *plane)
{
    *plane = (struct v4l2_plane){0};
    return (struct v4l2_buffer){
        .index = i, .type = capture_type, .memory = V4L2_MEMORY_MMAP,
        .length = 1, .m.planes = plane,
    };
}

static bool queue_buffer(struct marble_camera_source *source, unsigned i)
{
    struct v4l2_plane plane;
    struct v4l2_buffer buffer = capture_buffer(i, &plane);
    return camera_ioctl(source->fd, VIDIOC_QBUF, &buffer) == 0;
}

static bool wait_cci_suspend(void)
{
    static const char status[] = "/sys/bus/platform/devices/ac15000.cci/power/runtime_status";
    for (unsigned attempt = 0; attempt < 30; ++attempt) {
        char state[24];
        int fd = open(status, O_RDONLY | O_CLOEXEC);
        if (fd < 0)
            return false;
        ssize_t len = read(fd, state, sizeof(state));
        int error = errno;
        close(fd);
        if (len < 0) {
            errno = error;
            return false;
        }
        if (len == 10 && !memcmp(state, "suspended\n", 10))
            return true;
        usleep(100000);
    }
    errno = ETIMEDOUT;
    return false;
}

void marble_camera_close(struct marble_camera_source *source)
{
    if (!source)
        return;
    if (source->streaming) {
        enum v4l2_buf_type type = capture_type;
        if (camera_ioctl(source->fd, VIDIOC_STREAMOFF, &type) < 0)
            perror("marble_native_camera_streamoff");
    }
    for (unsigned i = 0; i < source->buffers; ++i)
        munmap(source->map[i].address, source->map[i].length);
    close(source->fd);
    free(source);
}

struct marble_camera_source *marble_camera_open(const char *device)
{
    int fd = open(device, O_RDWR | O_NONBLOCK | O_CLOEXEC | O_NOCTTY);
    if (fd < 0)
        return NULL;

    struct marble_camera_source *source = calloc(1, sizeof(*source));
    if (!source) {
        int error = errno;
        close(fd);
        errno = error;
        return NULL;
    }
    source->fd = fd;
    source->held = -1;

    struct stat st;
    struct v4l2_capability cap = {0};
    struct v4l2_format format = {.type = capture_type};
    if (fstat(fd, &st) < 0)
        goto failed;
    if (!S_ISCHR(st.st_mode)) {
        errno = ENODEV;
        goto failed;
    }
    if (camera_ioctl(fd, VIDIOC_QUERYCAP, &cap) < 0)
        goto failed;
    unsigned caps = cap.capabilities & V4L2_CAP_DEVICE_CAPS ? cap.device_caps : cap.capabilities;
    unsigned required = V4L2_CAP_VIDEO_CAPTURE_MPLANE | V4L2_CAP_STREAMING;
    if ((caps & required) != required ||
        strncmp((const char *)cap.driver, "qcom-camss", sizeof(cap.driver))) {
        errno = ENODEV;
        goto failed;
    }
    if (camera_ioctl(fd, VIDIOC_G_FMT, &format) < 0)
        goto failed;
    const struct v4l2_pix_format_mplane *pix = &format.fmt.pix_mp;
    const struct v4l2_plane_pix_format *plane_fmt = &pix->plane_fmt[0];
    if (pix->num_planes != 1 || pix->pixelformat != V4L2_PIX_FMT_SRGGB10P ||
        pix->width < 4 || pix->width % 4 || pix->height < 2 ||
        plane_fmt->bytesperline < (uint64_t)pix->width / 4 * 5 ||
        pix->height > plane_fmt->sizeimage / plane_fmt->bytesperline) {
        errno = EINVAL;
        goto failed;
    }
    source->width = pix->width;
    source->height = pix->height;
    source->stride = plane_fmt->bytesperline;

    if (!wait_cci_suspend())
        goto failed;
    struct v4l2_requestbuffers request = {
        .count = REQUESTED_BUFFERS, .type = capture_type, .memory = V4L2_MEMORY_MMAP,
    };
    if (camera_ioctl(fd, VIDIOC_REQBUFS, &request) < 0)
        goto failed;
    if (request.count < 2 || request.count > MAX_BUFFERS) {
        errno = ENOBUFS;
        goto failed;
    }

    for (unsigned i = 0; i < request.count; ++i) {
        struct v4l2_plane plane;
        struct v4l2_buffer buffer = capture_buffer(i, &plane);
        if (camera_ioctl(fd, VIDIOC_QUERYBUF, &buffer) < 0)
            goto failed;
        if (buffer.length != 1 || plane.length < plane_fmt->sizeimage) {
            errno = EIO;
            goto failed;
        }
        void *address = mmap(NULL, plane.length, PROT_READ | PROT_WRITE,
                             MAP_SHARED, fd, plane.m.mem_offset);
        if (address == MAP_FAILED)
            goto failed;
        source->map[source->buffers++] = (struct mapped_buffer){address, plane.length};
        if (!queue_buffer(source, i))
            goto failed;
    }
    enum v4l2_buf_type type = capture_type;
    if (camera_ioctl(fd, VIDIOC_STREAMON, &type) < 0)
        goto failed;
    source->streaming = true;
    fprintf(stderr, "marble_native_camera_source=streaming|device=%s|format=pRAA|width=%u|height=%u|stride=%u\n",
            device, source->width, source->height, source->stride);
    return source;

failed:
    {
        int error = errno;
        marble_camera_close(source);
        errno = error;
        return NULL;
    }
}

int marble_camera_fd(const struct marble_camera_source *source)
{
    return source->fd;
}

int marble_camera_next(struct marble_camera_source *source, struct marble_raw10_image *frame)
{
    if (source->held >= 0) {
        errno = EBUSY;
        return -1;
    }
    struct v4l2_plane plane;
    struct v4l2_buffer buffer = capture_buffer(0, &plane);
    if (camera_ioctl(source->fd, VIDIOC_DQBUF, &buffer) < 0)
        return errno == EAGAIN ? 0 : -1;

    size_t bytes = (size_t)source->height * source->stride;
    if (buffer.index >= source->buffers || buffer.length != 1 ||
        plane.bytesused > source->map[buffer.index].length ||
        plane.data_offset > plane.bytesused) {
        errno = EIO;
        return -1;
    }
    size_t payload = plane.bytesused - plane.data_offset;
    if (buffer.flags & V4L2_BUF_FLAG_ERROR || payload < bytes)
        return queue_buffer(source, buffer.index) ? 0 : -1;

    source->held = (int)buffer.index;
    *frame = (struct marble_raw10_image){
        .data = (uint8_t *)source->map[buffer.index].address + plane.data_offset,
        .size = payload, .width = source->width, .height = source->height,
        .stride = source->stride,
    };
    return 1;
}

bool marble_camera_release(struct marble_camera_source *source)
{
    if (source->held < 0) {
        errno = EINVAL;
        return false;
    }
    if (!queue_buffer(source, (unsigned)source->held))
        return false;
    source->held = -1;
    return true;
}
