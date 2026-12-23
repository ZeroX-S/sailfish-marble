#include "raw10-nv12.h"

/* The largest width requested by the Sailfish camera's NV12 modes. */
enum { MAX_OUTPUT_WIDTH = 1920, MAX_OUTPUT_HEIGHT = 1440 };

struct rgb10 {
    unsigned r, g, b;
};

static inline unsigned sample(const uint8_t *row, unsigned x)
{
    const uint8_t *group = row + (x / 4) * 5;
    unsigned index = x % 4;
    return ((unsigned)group[index] << 2) | ((group[4] >> (2 * index)) & 3);
}

static inline struct rgb10 demosaic(const struct marble_raw10_image *raw,
                                     unsigned x, unsigned y)
{
    /* Reflect one pixel at edges so reflected samples keep their Bayer colour. */
    unsigned left = x ? x - 1 : 1;
    unsigned right = x + 1 < raw->width ? x + 1 : x - 1;
    unsigned top = y ? y - 1 : 1;
    unsigned bottom = y + 1 < raw->height ? y + 1 : y - 1;
    const uint8_t *above = raw->data + (size_t)top * raw->stride;
    const uint8_t *row = raw->data + (size_t)y * raw->stride;
    const uint8_t *below = raw->data + (size_t)bottom * raw->stride;
    unsigned centre = sample(row, x);
    unsigned horizontal = (sample(row, left) + sample(row, right) + 1) / 2;
    unsigned vertical = (sample(above, x) + sample(below, x) + 1) / 2;

    if ((x ^ y) & 1) {
        if (y & 1)
            return (struct rgb10){vertical, centre, horizontal};
        return (struct rgb10){horizontal, centre, vertical};
    }

    unsigned green = (horizontal + vertical + 1) / 2;
    unsigned diagonal = (sample(above, left) + sample(above, right) +
                         sample(below, left) + sample(below, right) + 2) / 4;
    if (y & 1)
        return (struct rgb10){diagonal, green, centre};
    return (struct rgb10){centre, green, diagonal};
}

static inline uint8_t luma(struct rgb10 rgb)
{
    return 16 + (66 * (rgb.r / 4) + 129 * (rgb.g / 4) + 25 * (rgb.b / 4) + 128) / 256;
}

static unsigned map_pixel(unsigned position, unsigned extent,
                          unsigned offset, unsigned length)
{
    return offset + ((uint64_t)(2 * position + 1) * length) / (2 * extent);
}

bool marble_raw10_to_nv12(const struct marble_raw10_image *raw,
                         uint8_t *output, size_t output_size,
                         unsigned width, unsigned height, unsigned zoom_x100)
{
    if (!raw || !raw->data || !output || raw->width < 4 || raw->height < 2 ||
        raw->width % 4 || raw->stride < (uint64_t)raw->width / 4 * 5 ||
        raw->height > raw->size / raw->stride || !width || !height ||
        width > MAX_OUTPUT_WIDTH || height > MAX_OUTPUT_HEIGHT || ((width | height) & 1) ||
        height > (output_size / 3 * 2) / width || zoom_x100 < 100)
        return false;

    unsigned crop_w = raw->width;
    unsigned crop_h = raw->height;
    if ((uint64_t)crop_w * height > (uint64_t)crop_h * width)
        crop_w = (uint64_t)crop_h * width / height;
    else
        crop_h = (uint64_t)crop_w * height / width;
    crop_w = (uint64_t)crop_w * 100 / zoom_x100;
    crop_h = (uint64_t)crop_h * 100 / zoom_x100;
    if (crop_w < 2 || crop_h < 2)
        return false;

    unsigned x_offset = (raw->width - crop_w) / 2;
    unsigned y_offset = (raw->height - crop_h) / 2;
    unsigned columns[MAX_OUTPUT_WIDTH];
    for (unsigned x = 0; x < width; ++x)
        columns[x] = map_pixel(x, width, x_offset, crop_w);

    uint8_t *uv = output + (size_t)width * height;
    for (unsigned y = 0; y < height; y += 2) {
        unsigned y0 = map_pixel(y, height, y_offset, crop_h);
        unsigned y1 = map_pixel(y + 1, height, y_offset, crop_h);
        uint8_t *y_row = output + (size_t)y * width;
        for (unsigned x = 0; x < width; x += 2) {
            struct rgb10 p0 = demosaic(raw, columns[x], y0);
            struct rgb10 p1 = demosaic(raw, columns[x + 1], y0);
            struct rgb10 p2 = demosaic(raw, columns[x], y1);
            struct rgb10 p3 = demosaic(raw, columns[x + 1], y1);
            y_row[x] = luma(p0);
            y_row[x + 1] = luma(p1);
            y_row[width + x] = luma(p2);
            y_row[width + x + 1] = luma(p3);

            int r = p0.r + p1.r + p2.r + p3.r;
            int g = p0.g + p1.g + p2.g + p3.g;
            int b = p0.b + p1.b + p2.b + p3.b;
            *uv++ = (128 * 4096 + 2048 - 38 * r - 74 * g + 112 * b) / 4096;
            *uv++ = (128 * 4096 + 2048 + 112 * r - 94 * g - 18 * b) / 4096;
        }
    }
    return true;
}
