/* Exercise the installed libdroidmedia ABI against the software broker. */
#define _POSIX_C_SOURCE 200809L
#include "droidmediacodec.h"

#include <assert.h>
#include <dirent.h>
#include <stdatomic.h>
#include <stdio.h>
#include <time.h>

enum action { OBSERVE_EOS, FLUSH_AND_DRAIN, STOP, DESTROY };

struct test_case {
    DroidMediaCodec *codec;
    enum action action;
    atomic_int events;
};

static void pause_briefly(void)
{
    const struct timespec delay = {.tv_nsec = 1000000};
    nanosleep(&delay, NULL);
}

static void wait_for_eos(struct test_case *test, int expected)
{
    for (int i = 0; i < 5000 && atomic_load(&test->events) != expected; i++)
        pause_briefly();
    assert(atomic_load(&test->events) == expected);
}

static void on_eos(void *data)
{
    struct test_case *test = data;
    switch (test->action) {
    case FLUSH_AND_DRAIN:
        if (atomic_load(&test->events) == 0) {
            droid_media_codec_flush(test->codec);
            droid_media_codec_drain(test->codec);
        }
        break;
    case STOP:
        droid_media_codec_stop(test->codec);
        break;
    case DESTROY:
        droid_media_codec_destroy(test->codec);
        break;
    case OBSERVE_EOS:
        break;
    }
    atomic_fetch_add(&test->events, 1);
}

static void on_error(void *data, int error)
{
    (void)data;
    fprintf(stderr, "Unexpected broker error %d\n", error);
    assert(false);
}

static void start(struct test_case *test, bool external)
{
    DroidMediaCodecDecoderMetaData meta = {
        .parent = {.type = "video/x-vnd.on2.vp9", .width = 176, .height = 144,
                   .flags = external ? DROID_MEDIA_CODEC_USE_EXTERNAL_LOOP : 0},
    };
    DroidMediaCodecCallbacks callbacks = {.signal_eos = on_eos, .error = on_error};
    test->codec = droid_media_codec_create_decoder(&meta);
    assert(test->codec);
    droid_media_codec_set_callbacks(test->codec, &callbacks, test);
    assert(droid_media_codec_start(test->codec));
}

static unsigned count_directory(const char *path)
{
    DIR *dir = opendir(path);
    assert(dir);
    unsigned count = 0;
    for (struct dirent *entry; (entry = readdir(dir)); )
        if (entry->d_name[0] != '.')
            count++;
    closedir(dir);
    return count;
}

int main(void)
{
    const unsigned initial_fds = count_directory("/proc/self/fd");
    struct test_case threaded = {.action = OBSERVE_EOS};
    start(&threaded, false);
    droid_media_codec_drain(threaded.codec);
    wait_for_eos(&threaded, 1);
    droid_media_codec_flush(threaded.codec);
    droid_media_codec_drain(threaded.codec);
    wait_for_eos(&threaded, 2);
    droid_media_codec_destroy(threaded.codec);
    puts("codec_abi=threaded_flush_after_eos");

    struct test_case reentrant = {.action = FLUSH_AND_DRAIN};
    start(&reentrant, false);
    droid_media_codec_drain(reentrant.codec);
    wait_for_eos(&reentrant, 2);
    droid_media_codec_destroy(reentrant.codec);
    puts("codec_abi=flush_from_eos_callback");

    struct test_case stopping = {.action = STOP};
    start(&stopping, false);
    droid_media_codec_drain(stopping.codec);
    wait_for_eos(&stopping, 1);
    droid_media_codec_stop(stopping.codec);
    droid_media_codec_flush(stopping.codec);
    assert(droid_media_codec_start(stopping.codec));
    droid_media_codec_drain(stopping.codec);
    wait_for_eos(&stopping, 2);
    droid_media_codec_destroy(stopping.codec);
    puts("codec_abi=stop_from_callback_then_restart");

    struct test_case external = {.action = OBSERVE_EOS};
    start(&external, true);
    droid_media_codec_drain(external.codec);
    assert(droid_media_codec_loop(external.codec) == DROID_MEDIA_CODEC_LOOP_EOS);
    droid_media_codec_flush(external.codec);
    droid_media_codec_drain(external.codec);
    assert(droid_media_codec_loop(external.codec) == DROID_MEDIA_CODEC_LOOP_EOS);
    assert(atomic_load(&external.events) == 2);
    droid_media_codec_destroy(external.codec);
    puts("codec_abi=external_flush_after_eos");

    struct test_case destroying = {.action = DESTROY};
    start(&destroying, false);
    droid_media_codec_drain(destroying.codec);
    wait_for_eos(&destroying, 1);
    for (int i = 0; i < 5000 &&
         (count_directory("/proc/self/fd") != initial_fds || count_directory("/proc/self/task") != 1); i++)
        pause_briefly();
    assert(count_directory("/proc/self/fd") == initial_fds);
    assert(count_directory("/proc/self/task") == 1);
    puts("codec_abi=callback_destroy_worker_and_fds_released");
}
