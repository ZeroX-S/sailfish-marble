/* SPDX-License-Identifier: LGPL-2.1-or-later */
#ifndef MARBLE_HAP520_H
#define MARBLE_HAP520_H

#include <stdbool.h>
#include <stdint.h>

#define HAP520_RATE 24000
#define HAP520_MAX_PULSE_MS 60
/* 12963 * 9100 / 32767 = 3600 mV before the driver's board clamps. */
#define HAP520_MAX_MAGNITUDE 12963

enum haptics_mode { HAPTICS_FIFO, HAPTICS_CONSTANT, HAPTICS_RUMBLE };

struct haptics_device {
    int fd;
    int slot;
    enum haptics_mode mode;
    bool reserved;
};

struct haptics_pattern {
    unsigned int count, length_ms, interval_ms, magnitude, priority;
};

enum haptics_feedback {
    CLICK, WEAK_CLICK, STRONG_CLICK, DOUBLE_CLICK, NOTIFICATION, VIBRATION_300, RHYTHM
};

extern const struct haptics_pattern haptics_patterns[];

int haptics_open(struct haptics_device *device, bool fifo_only);
int haptics_reserve(struct haptics_device *device);
void haptics_close(struct haptics_device *device);
int haptics_start(struct haptics_device *device, unsigned int length_ms,
                  unsigned int magnitude);
int haptics_stop(struct haptics_device *device);

#endif
