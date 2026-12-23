// SPDX-License-Identifier: GPL-2.0-only
#define _GNU_SOURCE
#include <dlfcn.h>
#include <grp.h>
#include <hardware/audio.h>
#include <pthread.h>
#include <sched.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/mount.h>
#include <unistd.h>

#include "marble-pcm-acoustics.h"

enum { chunk = 960, capture_chunks = capture_frames / chunk, playback_chunks = 105 };

struct playback {
    struct audio_stream_out *stream;
    uint64_t presented;
    int status;
};

static void *play(void *context)
{
    struct playback *playback = context;
    int16_t buffer[chunk * channels];
    const struct timespec delay = {.tv_nsec = 320000000};
    nanosleep(&delay, NULL);
    for (size_t block = 0; block < playback_chunks; ++block) {
        unsigned int frequency = 0;
        if (block >= 10 && block < 35)
            frequency = first_tone;
        if (block >= 48 && block < 73)
            frequency = second_tone;
        for (size_t frame = 0; frame < chunk; ++frame) {
            int16_t sample = (int16_t)(4096 * sin(2 * M_PI * frequency * (block * chunk + frame) / rate));
            buffer[frame * channels] = sample;
            buffer[frame * channels + 1] = sample;
        }
        if (playback->stream->write(playback->stream, buffer, sizeof(buffer)) != sizeof(buffer)) {
            playback->status = 1;
            return NULL;
        }
    }
    struct timespec presentation;
    if (playback->stream->get_presentation_position(playback->stream,
            &playback->presented, &presentation) != 0)
        playback->status = 1;
    return NULL;
}

int main(int argc, char **argv)
{
    bool start_factory = argc == 3 && strcmp(argv[2], "--factory") == 0;
    if (argc != 2 && !start_factory)
        return 2;
    if (unshare(CLONE_NEWNS) < 0 ||
        mount(NULL, "/", NULL, MS_REC | MS_PRIVATE, NULL) < 0 ||
        mount(argv[1], "/dev/snd", NULL, MS_BIND, NULL) < 0 ||
        setgroups(0, NULL) < 0 || setgid(1005) < 0 || setuid(1041) < 0) {
        perror("prepare private Android audio devices");
        return 1;
    }
    if (start_factory) {
        const char *path = "/vendor/bin/hw/android.hardware.audio.service_64";
        execl(path, path, (char *)NULL);
        perror(path);
        return 1;
    }

    void *hardware = dlopen("libhardware.so", RTLD_NOW);
    if (!hardware) {
        fprintf(stderr, "marble_halium_audio_pcm=blocked|stage=libhardware|error=%s\n", dlerror());
        return 1;
    }
    int (*get_module)(const char *, const char *, const struct hw_module_t **) =
        dlsym(hardware, "hw_get_module_by_class");
    const struct hw_module_t *module = NULL;
    Dl_info loaded;
    if (!get_module || get_module(AUDIO_HARDWARE_MODULE_ID, "usb", &module) != 0 || !module ||
        !dladdr(module, &loaded) || strcmp(loaded.dli_fname, "/vendor/lib64/hw/audio.usb.default.so") != 0) {
        fprintf(stderr, "marble_halium_audio_pcm=blocked|stage=stock-audio-module\n");
        return 1;
    }
    struct audio_hw_device *device = NULL;
    struct audio_stream_out *output = NULL;
    struct audio_stream_in *input = NULL;
    int result = 1;
    const char *stage = "open-device";
    if (audio_hw_device_open(module, &device) != 0 || !device || device->init_check(device) != 0)
        goto done;

    struct audio_config playback_format = {
        .sample_rate = rate, .channel_mask = AUDIO_CHANNEL_OUT_STEREO, .format = AUDIO_FORMAT_PCM_16_BIT
    };
    stage = "open-output";
    int status = device->open_output_stream(device, 1, AUDIO_DEVICE_OUT_USB_DEVICE, AUDIO_OUTPUT_FLAG_NONE,
        &playback_format, &output, "card=0;device=0");
    if (status != 0 || !output || !output->get_presentation_position || playback_format.sample_rate != rate ||
        playback_format.channel_mask != AUDIO_CHANNEL_OUT_STEREO || playback_format.format != AUDIO_FORMAT_PCM_16_BIT) {
        fprintf(stderr, "marble_halium_audio_hal_stream|direction=out|status=%d|rate=%u|channels=%u|format=%u\n",
            status, playback_format.sample_rate, playback_format.channel_mask, playback_format.format);
        goto done;
    }
    struct audio_config capture_format = {
        .sample_rate = rate, .channel_mask = AUDIO_CHANNEL_IN_STEREO, .format = AUDIO_FORMAT_PCM_16_BIT
    };
    stage = "open-input";
    status = device->open_input_stream(device, 2, AUDIO_DEVICE_IN_USB_DEVICE, &capture_format, &input,
        AUDIO_INPUT_FLAG_NONE, "card=0;device=2", AUDIO_SOURCE_MIC);
    if (status != 0 || !input || capture_format.sample_rate != rate ||
        capture_format.channel_mask != AUDIO_CHANNEL_IN_STEREO || capture_format.format != AUDIO_FORMAT_PCM_16_BIT) {
        fprintf(stderr, "marble_halium_audio_hal_stream|direction=in|status=%d|rate=%u|channels=%u|format=%u\n",
            status, capture_format.sample_rate, capture_format.channel_mask, capture_format.format);
        goto done;
    }
    printf("marble_halium_audio_hal_streams=ready|module=usb|playback=0|capture=2|rate=48000\n");

    stage = "allocate-capture";
    int16_t *capture = calloc(capture_chunks * chunk * channels, sizeof(*capture));
    if (!capture)
        goto done;
    struct playback playback = {.stream = output};
    pthread_t worker;
    stage = "start-playback";
    if (pthread_create(&worker, NULL, play, &playback) != 0) {
        free(capture);
        goto done;
    }
    int status_in = 0;
    for (size_t index = 0; index < capture_chunks; ++index) {
        size_t bytes = chunk * channels * sizeof(*capture);
        if (input->read(input, capture + index * chunk * channels, bytes) != (ssize_t)bytes) {
            status_in = 1;
            break;
        }
    }
    pthread_join(worker, NULL);
    stage = "pcm-transfer";
    if (status_in == 0 && playback.status == 0 && playback.presented > 0) {
        stage = "acoustic-return";
        size_t first_peak = 0;
        size_t second_peak = 0;
        double first_ratio = find_tone(capture, NULL, first_tone, &first_peak);
        double second_ratio = find_tone(capture, NULL, second_tone, &second_peak);
        printf("marble_halium_audio_acoustic|first_window=%zu|second_window=%zu|first_ratio=%.2f|second_ratio=%.2f|presented=%llu\n",
            first_peak, second_peak, first_ratio, second_ratio, (unsigned long long)playback.presented);
        if (first_peak < second_peak && first_ratio >= 4 && second_ratio >= 4) {
            printf("marble_halium_audio_pcm=ready|module=usb|scope=physical-speaker-mic\n");
            result = 0;
        }
    }
    free(capture);

done:
    if (input)
        device->close_input_stream(device, input);
    if (output)
        device->close_output_stream(device, output);
    if (device)
        audio_hw_device_close(device);
    if (result)
        fprintf(stderr, "marble_halium_audio_pcm=blocked|stage=%s\n", stage);
    return result;
}
