// SPDX-License-Identifier: MIT
#include "dmabuf.h"

#include <errno.h>
#include <fcntl.h>
#include <linux/dma-buf.h>
#include <linux/dma-heap.h>
#include <string.h>
#include <sys/ioctl.h>

static int ioctl_retry(int fd, unsigned long request, void *argument)
{
    int result;
    do {
        result = ioctl(fd, request, argument);
    } while (result == -1 && errno == EINTR);
    return result == -1 ? -errno : result;
}

int vidc_alloc_dmabuf(int heap_fd, size_t size)
{
    struct dma_heap_allocation_data request = {
        .len = size, .fd_flags = O_RDWR | O_CLOEXEC,
    };
    int result = ioctl_retry(heap_fd, DMA_HEAP_IOCTL_ALLOC, &request);
    return result < 0 ? result : (int)request.fd;
}

int vidc_sync_dmabuf(int fd, uint64_t operation)
{
    struct dma_buf_sync sync = {.flags = operation};
    return ioctl_retry(fd, DMA_BUF_IOCTL_SYNC, &sync);
}

int vidc_copy_nv12(const struct v4l2_pix_format_mplane *format,
                  const struct v4l2_rect *visible, const void *source, size_t source_size,
                  void *destination, size_t destination_size)
{
    if (!source || !destination || format->pixelformat != V4L2_PIX_FMT_NV12 ||
        (format->field != V4L2_FIELD_NONE && format->field != V4L2_FIELD_ANY) ||
        format->num_planes != 1 ||
        visible->left < 0 || visible->top < 0 || ((visible->left | visible->top) & 1) ||
        !visible->width || !visible->height || ((visible->width | visible->height) & 1))
        return -EINVAL;
    size_t stride = format->plane_fmt[0].bytesperline;
    size_t left = (unsigned int)visible->left;
    size_t top = (unsigned int)visible->top;
    size_t width = visible->width;
    size_t height = visible->height;
    size_t storage_height = format->height;
    if (left > stride || width > stride - left || top > storage_height ||
        height > storage_height - top || stride > 16384 || storage_height > 16384)
        return -EINVAL;

    size_t luma_end = stride * storage_height;
    size_t uv_offset = luma_end + top / 2 * stride + left;
    size_t uv_end = uv_offset + (height / 2 - 1) * stride + width;
    if (uv_end > source_size || width * height * 3 / 2 > destination_size)
        return -ENOSPC;

    const uint8_t *y = (const uint8_t *)source + top * stride + left;
    const uint8_t *uv = (const uint8_t *)source + uv_offset;
    uint8_t *dest = destination;
    for (size_t row = 0; row < height; row++)
        memcpy(dest + row * width, y + row * stride, width);
    dest += height * width;
    for (size_t row = 0; row < height / 2; row++)
        memcpy(dest + row * width, uv + row * stride, width);
    return 0;
}
