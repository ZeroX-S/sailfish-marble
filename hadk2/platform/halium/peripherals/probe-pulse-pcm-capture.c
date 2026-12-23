// SPDX-License-Identifier: GPL-2.0-only
#define _GNU_SOURCE
#include <stdbool.h>
#include <stdio.h>

#include "marble-pcm-acoustics.h"

static bool read_capture(const char *path, int16_t *samples)
{
    FILE *file = fopen(path, "rb");
    if (!file)
        return false;
    const size_t count = capture_frames * channels;
    bool complete = fread(samples, sizeof(*samples), count, file) == count &&
                    fgetc(file) == EOF && !ferror(file);
    fclose(file);
    return complete;
}

int main(int argc, char **argv)
{
    if (argc != 3)
        return 2;
    static int16_t silence[capture_frames * channels];
    static int16_t samples[capture_frames * channels];
    if (!read_capture(argv[1], silence) || !read_capture(argv[2], samples)) {
        fprintf(stderr, "marble_halium_pulse=blocked|reason=incomplete-pcm-capture\n");
        return 1;
    }

    size_t first_peak = 0;
    size_t second_peak = 0;
    double first_ratio = find_tone(samples, silence, first_tone, &first_peak);
    double second_ratio = find_tone(samples, silence, second_tone, &second_peak);
    printf("marble_halium_pulse_acoustic|frequency=%d|ratio=%.2f|time_ms=%zu\n",
        first_tone, first_ratio, 100 * first_peak);
    printf("marble_halium_pulse_acoustic|frequency=%d|ratio=%.2f|time_ms=%zu\n",
        second_tone, second_ratio, 100 * second_peak);
    bool sequence = first_peak < second_peak && second_peak <= 24 &&
                    second_peak - first_peak >= 2 && second_peak - first_peak <= 8;
    return sequence && first_ratio >= 6 && second_ratio >= 6 ? 0 : 1;
}
