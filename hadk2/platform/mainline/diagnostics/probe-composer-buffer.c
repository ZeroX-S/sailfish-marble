/* Count rendered pixels in a linear scanout buffer without capturing its content. */
#define _POSIX_C_SOURCE 200809L
#include <drm.h>
#include <drm_fourcc.h>
#include <drm_mode.h>
#include <errno.h>
#include <fcntl.h>
#include <inttypes.h>
#include <linux/dma-buf.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <unistd.h>

static int dmabuf_sync(int fd, uint64_t flags)
{
    struct dma_buf_sync sync = {.flags = flags | DMA_BUF_SYNC_READ};
    int result;

    do {
        result = ioctl(fd, DMA_BUF_IOCTL_SYNC, &sync);
    } while (result < 0 && (errno == EINTR || errno == EAGAIN));
    return result;
}

static int count_pixels(int fd, const struct drm_mode_fb_cmd2 *frame)
{
    const size_t visible_width = 1080;
    size_t length = (size_t)frame->pitches[0] * frame->height + frame->offsets[0];
    off_t available = lseek(fd, 0, SEEK_END);
    if (available < 0 || (uint64_t)available < length || length > 32 * 1024 * 1024)
        return 1;

    const void *mapped = mmap(NULL, length, PROT_READ, MAP_SHARED, fd, 0);
    if (mapped == MAP_FAILED) {
        perror("map composer buffer");
        return 1;
    }
    if (dmabuf_sync(fd, DMA_BUF_SYNC_START) < 0) {
        perror("synchronize composer buffer");
        munmap((void *)mapped, length);
        return 1;
    }

    uint64_t nonblack = 0;
    uint64_t opaque = 0;
    uint64_t transitions = 0;
    const uint8_t *base = (const uint8_t *)mapped + frame->offsets[0];
    for (size_t y = 0; y < frame->height; y++) {
        const uint32_t *row = (const uint32_t *)(base + y * frame->pitches[0]);
        uint32_t previous = row[0] & 0xffffff;
        for (size_t x = 0; x < visible_width; x++) {
            uint32_t rgb = row[x] & 0xffffff;
            nonblack += rgb != 0;
            opaque += (row[x] >> 24) == 0xff;
            transitions += rgb != previous;
            previous = rgb;
        }
    }

    int result = dmabuf_sync(fd, DMA_BUF_SYNC_END);
    munmap((void *)mapped, length);
    if (result < 0) {
        perror("finish composer buffer synchronization");
        return 1;
    }
    printf("marble_composer_buffer=ready|fb=%" PRIu32 "|pixels=%zu|nonblack=%" PRIu64
           "|opaque=%" PRIu64 "|row_transitions=%" PRIu64 "\n", frame->fb_id,
           visible_width * frame->height, nonblack, opaque, transitions);
    return 0;
}

int main(int argc, char **argv)
{
    if (argc != 3) {
        fprintf(stderr, "Usage: %s DRM_DEVICE FRAMEBUFFER_ID\n", argv[0]);
        return 2;
    }
    char *end;
    errno = 0;
    unsigned long id = strtoul(argv[2], &end, 10);
    if (errno || *end || !id || id > UINT32_MAX)
        return 2;

    int device = open(argv[1], O_RDWR | O_CLOEXEC);
    if (device < 0) {
        perror("open DRM device");
        return 1;
    }
    struct drm_mode_fb_cmd2 frame = {.fb_id = (uint32_t)id};
    int result = 1;
    if (ioctl(device, DRM_IOCTL_MODE_GETFB2, &frame) < 0) {
        perror("read composer framebuffer");
    } else if ((frame.width == 1080 || frame.width == 1088) && frame.height == 2400 &&
               frame.pixel_format == DRM_FORMAT_ABGR8888 && frame.modifier[0] == 0 &&
               frame.handles[0] && !(frame.pitches[0] % 4) && !(frame.offsets[0] % 4) &&
               frame.pitches[0] >= frame.width * 4) {
        struct drm_prime_handle prime = {.handle = frame.handles[0], .flags = DRM_CLOEXEC};
        if (ioctl(device, DRM_IOCTL_PRIME_HANDLE_TO_FD, &prime) < 0) {
            perror("export composer buffer");
        } else {
            result = count_pixels(prime.fd, &frame);
            close(prime.fd);
        }
    } else {
        fputs("marble_composer_buffer=blocked|reason=unsupported-framebuffer\n", stderr);
    }
    close(device);
    return result;
}
