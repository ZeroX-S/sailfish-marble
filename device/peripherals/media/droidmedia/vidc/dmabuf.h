// SPDX-License-Identifier: MIT
#ifndef MARBLE_DMABUF_H
#define MARBLE_DMABUF_H

#include <stddef.h>
#include <stdint.h>
#include <time.h>
#include <linux/videodev2.h>

int vidc_alloc_dmabuf(int heap_fd, size_t size);
int vidc_sync_dmabuf(int fd, uint64_t operation);
// Copy visible progressive NV12 from the driver's padded single plane to a
// tightly packed destination. source begins at the V4L2 plane's data_offset.
int vidc_copy_nv12(const struct v4l2_pix_format_mplane *format,
                  const struct v4l2_rect *visible, const void *source, size_t source_size,
                  void *destination, size_t destination_size);

#endif
