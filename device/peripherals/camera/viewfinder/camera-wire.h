#ifndef MARBLE_CAMERA_WIRE_H
#define MARBLE_CAMERA_WIRE_H

/* UNIX stream, already authorized by dispatch-camera. Legacy selectors '0'
 * and '1' still get unframed VGA. V3 sends {'M', camera, 'a'+mode}; the worker
 * echoes the selected mode before sending fixed-size tightly packed NV12.
 * Dimensions never come from a peer. No memory or fds are shared with clients. */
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
       MARBLE_MAX_FRAME = 1920 * 1440 * 3 / 2 };

#endif
