#ifndef MARBLE_CAMERA_WIRE_H
#define MARBLE_CAMERA_WIRE_H

#include <stddef.h>
#include <stdint.h>
#include <string.h>

/* Authorized UNIX stream. A legacy camera ID requests unframed VGA.
 * V3 {'M', id, 'a'+mode}: mode byte, then {'V' or 'F', packed NV12}.
 * V4 {'S', id, 'a'+mode}: mode byte with SCM_RIGHTS, then {'V' or 'F', slot}.
 * The client returns '0'+slot when its last reference to that frame is gone.
 * Framed clients can send {'Z', hi, lo} to set zoom in hundredths.
 * Opt-in 'm'/'s' requests append an initial Z packet to the V3/V4 request.
 * Their ordinary one-byte mode reply is followed by the HAL zoom limit
 * (four bytes, IEEE 754 binary32, big endian), then ordinary frames.
 * An unavailable SHM transport still replies with just a mode byte, no fd. */
#define MARBLE_ZOOM_1X 100u
#define MARBLE_ZOOM_COMMAND(z) 'Z', (uint8_t)((z) >> 8), (uint8_t)(z)

static inline void marble_encode_zoom_limit(uint8_t bytes[4], float limit)
{
    uint32_t bits;
    memcpy(&bits, &limit, sizeof(bits));
    bytes[0] = bits >> 24;
    bytes[1] = bits >> 16;
    bytes[2] = bits >> 8;
    bytes[3] = bits;
}

static inline float marble_decode_zoom_limit(const uint8_t bytes[4])
{
    uint32_t bits = (uint32_t)bytes[0] << 24 | (uint32_t)bytes[1] << 16 |
        (uint32_t)bytes[2] << 8 | bytes[3];
    float limit;
    memcpy(&limit, &bits, sizeof(limit));
    return limit;
}
#define MARBLE_MODES(X) \
    X(640, 480) \
    X(1280, 960) \
    X(1280, 720) \
    X(1920, 1080) \
    X(1920, 1440)

#define MARBLE_MODE(w,h) {w, h},
static const struct marble_mode { unsigned width, height; } marble_modes[] = {
    MARBLE_MODES(MARBLE_MODE)
};
#undef MARBLE_MODE

enum { MARBLE_MODE_COUNT = sizeof(marble_modes) / sizeof(marble_modes[0]),
       MARBLE_MAX_FRAME = 1920 * 1440 * 3 / 2, MARBLE_SHM_SLOTS = 4 };

static inline size_t marble_slot_stride(size_t frame_bytes, size_t page_bytes)
{
    return (frame_bytes + page_bytes - 1) / page_bytes * page_bytes;
}

#endif
