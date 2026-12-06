/* SPDX-License-Identifier: LGPL-2.1-or-later */
#include "hap520.h"

#include <errno.h>
#include <fcntl.h>
#include <glob.h>
#include <linux/input.h>
#include <math.h>
#include <stddef.h>
#include <stdio.h>
#include <string.h>
#include <sys/file.h>
#include <sys/ioctl.h>
#include <unistd.h>

#define HAP520_NAME "qcom-hv-haptics"
#define FREQUENCY_PATH "/sys/class/qcom-haptics/lra_frequency_hz"
#define ARRAY_BITS(max) (((max) / 8) + 1)
#define HAS_BIT(bits, bit) ((bits)[(bit) / 8] & (1U << ((bit) % 8)))
#define TAU 6.28318530717958647693

struct hap520_descriptor {
    uint32_t id, length, sample_rate, pad;
    uint64_t samples_ptr;
};

_Static_assert(sizeof(void *) == 8, "native 64-bit userspace required");
_Static_assert(sizeof(struct hap520_descriptor) == 24, "HAP520 descriptor size");
_Static_assert(offsetof(struct hap520_descriptor, samples_ptr) == 16,
               "HAP520 descriptor sample pointer");

const struct haptics_pattern haptics_patterns[] = {
    [CLICK]         = { 1, 16,   0, 11000, 0 },
    [WEAK_CLICK]    = { 1, 12,   0,  8500, 0 },
    [STRONG_CLICK]  = { 1, 20,   0, HAP520_MAX_MAGNITUDE, 0 },
    [DOUBLE_CLICK]  = { 2, 16,  55, 11000, 1 },
    [NOTIFICATION]  = { 2, 35, 110, 12200, 1 },
    [VIBRATION_300] = { 3, 60, 120, 12200, 2 },
    [RHYTHM]        = { 3, 60, 300, HAP520_MAX_MAGNITUDE, 2 },
};

static double resonance(void)
{
    FILE *file = fopen(FREQUENCY_PATH, "re");
    unsigned int decihz = 0;
    char units[3] = "";
    if (file) {
        int fields = fscanf(file, "%u %2s", &decihz, units);
        if (fields < 1 || (fields == 2 && strcmp(units, "Hz")))
            decihz = 0;
        fclose(file);
    }
    if (!decihz)
        return 170.0;
    if (decihz < 1500)
        return 150.0;
    if (decihz > 2000)
        return 200.0;
    return decihz / 10.0;
}

int haptics_open(struct haptics_device *device, bool fifo_only)
{
    glob_t nodes = {0};
    int result = glob("/dev/input/event[0-9]*", 0, NULL, &nodes);
    int error = ENODEV;

    *device = (struct haptics_device){ .fd = -1, .slot = -1 };
    if (result != 0)
        goto done;

    for (size_t i = 0; i < nodes.gl_pathc; ++i) {
        unsigned char types[ARRAY_BITS(EV_MAX)] = {0};
        unsigned char caps[ARRAY_BITS(FF_MAX)] = {0};
        char name[256] = {0};
        int fd = open(nodes.gl_pathv[i], O_RDWR | O_CLOEXEC);
        if (fd < 0) {
            if (errno == EACCES)
                error = EACCES;
            continue;
        }

        if (ioctl(fd, EVIOCGNAME(sizeof(name) - 1), name) >= 0 &&
            ioctl(fd, EVIOCGBIT(0, sizeof(types)), types) >= 0 &&
            HAS_BIT(types, EV_FF) &&
            ioctl(fd, EVIOCGBIT(EV_FF, sizeof(caps)), caps) >= 0) {
            if (!strcmp(name, HAP520_NAME)) {
                if (HAS_BIT(caps, FF_PERIODIC) && HAS_BIT(caps, FF_CUSTOM)) {
                    haptics_close(device);
                    *device = (struct haptics_device){ .fd = fd, .slot = -1, .mode = HAPTICS_FIFO };
                    break;
                }
                /* A device of this name may have the incompatible DT-only ABI. */
            } else if (!fifo_only) {
                bool constant = HAS_BIT(caps, FF_CONSTANT);
                /* FF core can advertise rumble through periodic sine emulation. */
                bool rumble = HAS_BIT(caps, FF_RUMBLE) &&
                              (!HAS_BIT(caps, FF_CUSTOM) || HAS_BIT(caps, FF_SINE));
                if ((constant && (device->fd < 0 || device->mode == HAPTICS_RUMBLE)) ||
                    (rumble && device->fd < 0)) {
                    haptics_close(device);
                    *device = (struct haptics_device){
                        .fd = fd, .slot = -1,
                        .mode = constant ? HAPTICS_CONSTANT : HAPTICS_RUMBLE
                    };
                    continue;
                }
            }
        }
        close(fd);
    }

done:
    globfree(&nodes);
    if (device->fd >= 0)
        return 0;
    errno = error;
    return -1;
}

int haptics_reserve(struct haptics_device *device)
{
    if (flock(device->fd, LOCK_EX | LOCK_NB) < 0)
        return -1;
    device->reserved = true;
    return 0;
}

static int set_play(const struct haptics_device *device, int value)
{
    struct input_event event = {
        .type = EV_FF, .code = device->slot, .value = value
    };
    ssize_t count;
    do {
        count = write(device->fd, &event, sizeof(event));
    } while (count < 0 && errno == EINTR);
    if (count == (ssize_t)sizeof(event))
        return 0;
    if (count >= 0)
        errno = EIO;
    return -1;
}

static int effect_ioctl(int fd, unsigned long command, unsigned long argument)
{
    int result;
    do {
        result = ioctl(fd, command, argument);
    } while (result < 0 && errno == EINTR);
    return result;
}

int haptics_start(struct haptics_device *device, unsigned int length_ms,
                  unsigned int magnitude)
{
    int8_t samples[HAP520_RATE * HAP520_MAX_PULSE_MS / 1000];
    struct hap520_descriptor desc = {0};
    struct ff_effect effect = { .id = -1 };

    if (device->fd < 0 || device->slot >= 0 || length_ms == 0 ||
        length_ms > HAP520_MAX_PULSE_MS || magnitude == 0 ||
        magnitude > HAP520_MAX_MAGNITUDE) {
        errno = EINVAL;
        return -1;
    }

    effect.replay.length = length_ms;
    if (device->mode == HAPTICS_FIFO) {
        const unsigned int ramp = HAP520_RATE * 3 / 1000;
        const double phase_step = TAU * resonance() / HAP520_RATE;
        desc.length = HAP520_RATE * length_ms / 1000;
        desc.sample_rate = HAP520_RATE;
        desc.samples_ptr = (uintptr_t)samples;
        for (unsigned int i = 0; i < desc.length; ++i) {
            unsigned int tail = desc.length - 1 - i;
            unsigned int edge = i < tail ? i : tail;
            double envelope = edge < ramp ? (1.0 - cos(TAU * edge / (2 * ramp))) / 2 : 1.0;
            samples[i] = lround(104.0 * envelope * sin(phase_step * i));
        }

        effect.type = FF_PERIODIC;
        effect.u.periodic.waveform = FF_CUSTOM;
        effect.u.periodic.magnitude = magnitude;
        /* The downstream driver interprets custom_len as bytes. */
        effect.u.periodic.custom_len = sizeof(desc);
        effect.u.periodic.custom_data = (int16_t *)&desc;
    } else if (device->mode == HAPTICS_CONSTANT) {
        effect.type = FF_CONSTANT;
        effect.u.constant.level = magnitude * 2;
    } else {
        effect.type = FF_RUMBLE;
        effect.u.rumble.strong_magnitude = magnitude * 2;
        effect.u.rumble.weak_magnitude = magnitude * 2;
    }

    /* Cooperate with the direct verification helper on the single hardware lane. */
    if (!device->reserved && flock(device->fd, LOCK_EX | LOCK_NB) < 0)
        return -1;
    if (effect_ioctl(device->fd, EVIOCSFF, (uintptr_t)&effect) < 0) {
        int error = errno;
        if (!device->reserved)
            flock(device->fd, LOCK_UN);
        errno = error;
        return -1;
    }
    device->slot = effect.id;
    if (set_play(device, 1) < 0) {
        int error = errno;
        haptics_stop(device);
        errno = error;
        return -1;
    }
    return 0;
}

int haptics_stop(struct haptics_device *device)
{
    if (device->slot < 0)
        return 0;

    int play_error = set_play(device, 0) < 0 ? errno : 0;
    int result = effect_ioctl(device->fd, EVIOCRMFF, device->slot);
    int erase_error = errno;
    device->slot = -1;
    if (result == 0 && !device->reserved && flock(device->fd, LOCK_UN) < 0) {
        result = -1;
        erase_error = errno;
    }
    if (result < 0) {
        /* Closing evdev also releases slots owned by this descriptor. */
        close(device->fd);
        device->fd = -1;
        device->reserved = false;
        errno = erase_error;
        return -1;
    }
    if (play_error) {
        errno = play_error;
        return -1;
    }
    return 0;
}

void haptics_close(struct haptics_device *device)
{
    if (device->fd >= 0) {
        haptics_stop(device);
        if (device->fd >= 0)
            close(device->fd);
        device->fd = -1;
        device->reserved = false;
    }
}
