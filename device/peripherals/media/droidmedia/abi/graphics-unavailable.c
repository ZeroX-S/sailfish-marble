// SPDX-License-Identifier: MIT
#include "droidmedia.h"
#include "droidmediaconstants.h"
#include "droidmediaconvert.h"
#include "backend.h"

#include <stdlib.h>
#include <string.h>

void droid_media_colour_format_constants_init(DroidMediaColourFormatConstants *c)
{
    *c = (DroidMediaColourFormatConstants){
        .QOMX_COLOR_FormatYUV420PackedSemiPlanar32m = 0x7fa30c04,
        .QOMX_COLOR_FormatYUV420PackedSemiPlanar64x32Tile2m8ka = 0x7fa30c03,
        .OMX_COLOR_FormatYUV420Planar = MARBLE_I420,
        .OMX_COLOR_FormatYUV420PackedPlanar = 20,
        .OMX_COLOR_FormatYUV420SemiPlanar = MARBLE_NV12,
        .OMX_COLOR_FormatYUV422SemiPlanar = 24,
        .OMX_COLOR_FormatL8 = 35,
        .OMX_COLOR_FormatYCbYCr = 25,
        .OMX_COLOR_FormatYCrYCb = 26,
        .OMX_COLOR_FormatCbYCrY = 27,
        .OMX_COLOR_Format32bitARGB8888 = 16,
        .OMX_COLOR_Format32bitBGRA8888 = 15,
        .OMX_COLOR_Format16bitRGB565 = 6,
        .OMX_COLOR_Format16bitBGR565 = 7,
        .OMX_COLOR_FormatYUV420Flexible = 0x7f420888,
    };
}

void droid_media_pixel_format_constants_init(DroidMediaPixelFormatConstants *c)
{
    *c = (DroidMediaPixelFormatConstants){
        .HAL_PIXEL_FORMAT_RGBA_8888 = 1, .HAL_PIXEL_FORMAT_RGBX_8888 = 2,
        .HAL_PIXEL_FORMAT_RGB_888 = 3, .HAL_PIXEL_FORMAT_RGB_565 = 4,
        .HAL_PIXEL_FORMAT_BGRA_8888 = 5, .HAL_PIXEL_FORMAT_YV12 = 0x32315659,
        .HAL_PIXEL_FORMAT_RAW_SENSOR = 0x20, .HAL_PIXEL_FORMAT_YCrCb_420_SP = 0x11,
        .HAL_PIXEL_FORMAT_YCbCr_422_SP = 0x10, .HAL_PIXEL_FORMAT_YCbCr_422_I = 0x14,
        .QOMX_COLOR_FormatYUV420PackedSemiPlanar32m = 0x7fa30c04,
        .QOMX_COLOR_FormatYUV420PackedSemiPlanar64x32Tile2m8ka = 0x7fa30c03,
    };
}

struct _DroidMediaConvert {
    size_t bytes;
};

DroidMediaConvert *droid_media_convert_create(void)
{
    return calloc(1, sizeof(DroidMediaConvert));
}

void droid_media_convert_destroy(DroidMediaConvert *convert)
{
    free(convert);
}

void droid_media_convert_set_crop_rect(DroidMediaConvert *convert, DroidMediaRect rect,
                                       int32_t width, int32_t height)
{
    if (!convert)
        return;
    convert->bytes = 0;
    if (width > 0 && height > 0 && width <= 8192 && height <= 8192 &&
        !rect.left && !rect.top && rect.right == width && rect.bottom == height)
        convert->bytes = (size_t)width * height + 2U * (((size_t)width + 1) / 2) * ((height + 1) / 2);
}

bool droid_media_convert_is_i420(DroidMediaConvert *convert)
{
    return convert != NULL;
}

bool droid_media_convert_to_i420(DroidMediaConvert *convert, DroidMediaData *input, void *out)
{
    if (!convert || !convert->bytes || !input || !input->data || !out ||
        input->size < 0 || (size_t)input->size < convert->bytes)
        return false;
    memcpy(out, input->data, convert->bytes);
    return true;
}

DroidMediaBuffer *droid_media_buffer_create(uint32_t width DM_UNUSED, uint32_t height DM_UNUSED,
                                            uint32_t format DM_UNUSED)
{
    return NULL;
}

void *droid_media_buffer_lock(DroidMediaBuffer *buffer DM_UNUSED, uint32_t flags DM_UNUSED)
{
    return NULL;
}

bool droid_media_buffer_lock_ycbcr(DroidMediaBuffer *buffer DM_UNUSED, uint32_t flags DM_UNUSED,
                                  DroidMediaBufferYCbCr *out)
{
    if (out)
        *out = (DroidMediaBufferYCbCr){0};
    return false;
}

void droid_media_buffer_unlock(DroidMediaBuffer *buffer DM_UNUSED) {}
void droid_media_buffer_destroy(DroidMediaBuffer *buffer DM_UNUSED) {}

void droid_media_buffer_get_info(DroidMediaBuffer *buffer DM_UNUSED, DroidMediaBufferInfo *info)
{
    if (info)
        *info = (DroidMediaBufferInfo){0};
}

#define BUFFER_ZERO(type, name) \
    type droid_media_buffer_get_##name(DroidMediaBuffer *buffer DM_UNUSED) { return (type)0; }

BUFFER_ZERO(uint32_t, transform)
BUFFER_ZERO(uint32_t, scaling_mode)
BUFFER_ZERO(uint32_t, width)
BUFFER_ZERO(uint32_t, height)
BUFFER_ZERO(int64_t, timestamp)
BUFFER_ZERO(uint64_t, frame_number)
BUFFER_ZERO(const void *, handle)
BUFFER_ZERO(void *, user_data)
#undef BUFFER_ZERO

DroidMediaRect droid_media_buffer_get_crop_rect(DroidMediaBuffer *buffer DM_UNUSED)
{
    return (DroidMediaRect){0};
}

void droid_media_buffer_release(DroidMediaBuffer *buffer DM_UNUSED, EGLDisplay display DM_UNUSED,
                                EGLSyncKHR fence DM_UNUSED) {}

void droid_media_buffer_set_user_data(DroidMediaBuffer *buffer DM_UNUSED, void *data DM_UNUSED) {}

DroidMediaBuffer *droid_media_buffer_queue_acquire_buffer(DroidMediaBufferQueue *queue DM_UNUSED,
                                                         DroidMediaBufferCallbacks *cb DM_UNUSED)
{
    return NULL;
}
bool droid_media_buffer_queue_acquire_and_release(DroidMediaBufferQueue *queue DM_UNUSED,
                                                 DroidMediaBufferInfo *info DM_UNUSED)
{
    return false;
}
void droid_media_buffer_queue_set_callbacks(DroidMediaBufferQueue *queue DM_UNUSED,
                                           DroidMediaBufferQueueCallbacks *cb DM_UNUSED,
                                           void *data DM_UNUSED) {}
int droid_media_buffer_queue_length(void) { return 0; }
