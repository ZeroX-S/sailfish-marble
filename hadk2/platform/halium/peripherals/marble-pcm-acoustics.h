// SPDX-License-Identifier: GPL-2.0-only
#ifndef MARBLE_PCM_ACOUSTICS_H
#define MARBLE_PCM_ACOUSTICS_H

#include <math.h>
#include <stddef.h>
#include <stdint.h>

enum {
    rate = 48000, channels = 2, window = 4800, capture_frames = rate * 3,
    first_tone = 1103, second_tone = 1571
};

static double band_power(const int16_t *samples, unsigned int frequency)
{
    double strongest = 0;
    double coefficient = 2 * cos(2 * M_PI * frequency / rate);
    for (size_t channel = 0; channel < channels; ++channel) {
        double last = 0;
        double previous = 0;
        for (size_t frame = 0; frame < window; ++frame) {
            double current = samples[frame * channels + channel] + coefficient * last - previous;
            previous = last;
            last = current;
        }
        double power = last * last + previous * previous - coefficient * last * previous;
        if (power > strongest)
            strongest = power;
    }
    return strongest;
}

static double find_tone(const int16_t *samples, const int16_t *silence, unsigned int frequency,
                        size_t *peak_at)
{
    const size_t count = capture_frames / window;
    const size_t quiet_windows = silence ? count : 2;
    const int16_t *quiet_samples = silence ? silence : samples;
    double background = 1;
    for (size_t index = 0; index < quiet_windows; ++index) {
        double signal = band_power(quiet_samples + index * window * channels, frequency);
        background = fmax(background, signal);
    }

    double peak = 0;
    for (size_t index = 2; index < count; ++index) {
        double signal = band_power(samples + index * window * channels, frequency);
        if (signal > peak) {
            peak = signal;
            *peak_at = index;
        }
    }
    const int16_t *peak_samples = samples + *peak_at * window * channels;
    double nearby = fmax(band_power(peak_samples, frequency - 40), band_power(peak_samples, frequency + 40));
    return sqrt(peak / fmax(background, nearby));
}

#endif
