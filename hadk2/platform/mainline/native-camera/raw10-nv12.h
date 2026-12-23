#ifndef MARBLE_RAW10_NV12_H
#define MARBLE_RAW10_NV12_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

struct marble_raw10_image {
    const uint8_t *data;
    size_t size;
    unsigned width;
    unsigned height;
    unsigned stride;
};

bool marble_raw10_to_nv12(const struct marble_raw10_image *raw,
                         uint8_t *output, size_t output_size,
                         unsigned width, unsigned height, unsigned zoom_x100);

#endif
