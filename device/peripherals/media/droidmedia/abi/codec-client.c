// SPDX-License-Identifier: MIT
#define _GNU_SOURCE
#include "droidmediacodec.h"
#include "droidmediaconstants.h"
#include "droidmediaconvert.h"
#include "backend.h"

#include <errno.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <time.h>
#include <unistd.h>

struct _DroidMediaCodec {
    int socket;
    int error;
    pthread_mutex_t lock;
    pthread_cond_t ready;
    pthread_t thread;
    unsigned int generation;
    unsigned int stop_waiters;
    bool running, work, thread_started, external, eos, described;
    bool destroying, destroy_from_worker;
    char mime[48];
    DroidMediaCodecMetaData output;
    DroidMediaCodecCallbacks callback;
    DroidMediaCodecDataCallbacks data_callback;
    void *callback_data, *frame_data;
};

static bool mime_copy(char *out, const char *input)
{
    if (!input || strlen(input) >= 48)
        return false;
    strcpy(out, input);
    return true;
}

void _droid_media_init(void) {}
bool droid_media_init(void) { return true; }
void droid_media_deinit(void) {}

bool droid_media_codec_is_supported(DroidMediaCodecMetaData *meta, bool encoder)
{
    struct codec_msg msg = {.op = CODEC_QUERY, .flags = encoder ? CODEC_ENCODE : 0};
    if (!meta || !mime_copy(msg.mime, meta->type))
        return false;
    int sock = codec_connect();
    if (sock < 0)
        return false;
    int output;
    int result = codec_exchange(sock, &msg, -1, &output);
    if (output >= 0)
        close(output);
    close(sock);
    return result == 0;
}

unsigned int droid_media_codec_get_supported_color_formats(DroidMediaCodecMetaData *meta,
                                                          int encoder, uint32_t *formats,
                                                          unsigned int max_formats)
{
    if (!formats || !max_formats || !droid_media_codec_is_supported(meta, encoder))
        return 0;
    formats[0] = MARBLE_I420;
    if (max_formats < 2)
        return 1;
    formats[1] = MARBLE_NV12;
    return 2;
}

static int request(DroidMediaCodec *codec, struct codec_msg *msg)
{
    int output;
    int result = codec_exchange(codec->socket, msg, -1, &output);
    if (output >= 0)
        close(output);
    return result;
}

static int init_ready(pthread_cond_t *ready)
{
    pthread_condattr_t attr;
    int result = pthread_condattr_init(&attr);
    if (result)
        return result;
    result = pthread_condattr_setclock(&attr, CLOCK_MONOTONIC);
    if (!result)
        result = pthread_cond_init(ready, &attr);
    pthread_condattr_destroy(&attr);
    return result;
}

static DroidMediaCodec *create_codec(DroidMediaCodecMetaData *meta, struct codec_msg *msg,
                                     const DroidMediaData *data)
{
    if (!meta || !mime_copy(msg->mime, meta->type))
        return NULL;
    int sock = codec_connect();
    if (sock < 0)
        return NULL;
    int input = -1;
    if (data && data->size > 0) {
        input = codec_memfd(data->data, (size_t)data->size);
        if (input < 0)
            goto failed;
        msg->size = (uint32_t)data->size;
    }
    if (!strncmp(msg->mime, "audio/", 6)) {
        msg->rate = meta->sample_rate;
        msg->channels = meta->channels;
        msg->width = msg->height = msg->fps = msg->stride = msg->slice = msg->format = 0;
    } else {
        msg->width = meta->width;
        msg->height = meta->height;
        msg->fps = meta->fps;
    }
    msg->op = CODEC_OPEN;
    int output;
    int result = codec_exchange(sock, msg, input, &output);
    if (output >= 0)
        close(output);
    if (input >= 0)
        close(input);
    if (result < 0)
        goto failed;

    DroidMediaCodec *codec = calloc(1, sizeof *codec);
    if (!codec)
        goto failed;
    codec->socket = sock;
    if (pthread_mutex_init(&codec->lock, NULL)) {
        free(codec);
        goto failed;
    }
    if (init_ready(&codec->ready)) {
        pthread_mutex_destroy(&codec->lock);
        free(codec);
        goto failed;
    }
    mime_copy(codec->mime, meta->type);
    codec->output = *meta;
    codec->output.hal_format = MARBLE_I420;
    codec->output.type = codec->mime;
    codec->external = (meta->flags & DROID_MEDIA_CODEC_USE_EXTERNAL_LOOP) != 0;
    return codec;

failed:
    close(sock);
    return NULL;
}

DroidMediaCodec *droid_media_codec_create_decoder(DroidMediaCodecDecoderMetaData *meta)
{
    if (!meta)
        return NULL;
    struct codec_msg msg = {.format = meta->color_format};
    return create_codec(&meta->parent, &msg, &meta->codec_data);
}

DroidMediaCodec *droid_media_codec_create_encoder(DroidMediaCodecEncoderMetaData *meta)
{
    if (!meta || !meta->parent.type ||
        (!strncmp(meta->parent.type, "video/", 6) && meta->meta_data))
        return NULL;
    struct codec_msg msg = {.flags = CODEC_ENCODE, .format = meta->color_format,
                            .bitrate = meta->bitrate, .stride = meta->stride,
                            .slice = meta->slice_height};
    return create_codec(&meta->parent, &msg, NULL);
}

DroidMediaBufferQueue *droid_media_codec_get_buffer_queue(DroidMediaCodec *codec DM_UNUSED)
{
    return NULL;
}

void droid_media_codec_set_callbacks(DroidMediaCodec *codec, DroidMediaCodecCallbacks *cb, void *data)
{
    pthread_mutex_lock(&codec->lock);
    codec->callback = cb ? *cb : (DroidMediaCodecCallbacks){0};
    codec->callback_data = data;
    pthread_mutex_unlock(&codec->lock);
}

void droid_media_codec_set_data_callbacks(DroidMediaCodec *codec, DroidMediaCodecDataCallbacks *cb,
                                         void *data)
{
    pthread_mutex_lock(&codec->lock);
    codec->data_callback = cb ? *cb : (DroidMediaCodecDataCallbacks){0};
    codec->frame_data = data;
    pthread_mutex_unlock(&codec->lock);
}

static void tick(pthread_cond_t *cond, pthread_mutex_t *mutex)
{
    struct timespec now;
    clock_gettime(CLOCK_MONOTONIC, &now);
    now.tv_nsec += 4000000;
    if (now.tv_nsec >= 1000000000) {
        now.tv_sec++;
        now.tv_nsec -= 1000000000;
    }
    pthread_cond_timedwait(cond, mutex, &now);
}

static int64_t nanoseconds(int64_t us)
{
    if (us > INT64_MAX / 1000 || us < INT64_MIN / 1000)
        return 0;
    return us * 1000;
}

DroidMediaCodecLoopReturn droid_media_codec_loop(DroidMediaCodec *codec)
{
    struct codec_msg msg;
    int result, fd = -1;
    pthread_mutex_lock(&codec->lock);
    for (;;) {
        if (!codec->running || codec->eos) {
            pthread_mutex_unlock(&codec->lock);
            return DROID_MEDIA_CODEC_LOOP_EOS;
        }
        if (codec->error) {
            result = codec->error;
            break;
        }
        if (!codec->work) {
            pthread_cond_wait(&codec->ready, &codec->lock);
            continue;
        }
        msg = (struct codec_msg){.op = CODEC_PULL};
        result = codec_exchange(codec->socket, &msg, -1, &fd);
        if (result != -EAGAIN)
            break;
        tick(&codec->ready, &codec->lock);
    }
    if (result < 0)
        msg = (struct codec_msg){0};
    bool changed = ((msg.width || msg.rate) && !codec->described) ||
                   (msg.width && (codec->output.width != msg.width ||
                                   codec->output.height != msg.height ||
                                   codec->output.hal_format != msg.format)) ||
                   (msg.rate && (codec->output.sample_rate != msg.rate ||
                                 codec->output.channels != msg.channels));
    if (msg.width) {
        codec->output.width = msg.width;
        codec->output.height = msg.height;
        codec->output.hal_format = msg.format;
        codec->output.stride = msg.width;
        codec->output.slice_height = msg.height;
    }
    if (msg.rate) {
        codec->output.sample_rate = msg.rate;
        codec->output.channels = msg.channels;
    }
    codec->described |= msg.width || msg.rate;
    DroidMediaCodecMetaData info = codec->output;
    DroidMediaCodecCallbacks cb = codec->callback;
    DroidMediaCodecDataCallbacks frames = codec->data_callback;
    void *user = codec->callback_data, *frame_user = codec->frame_data;
    void *data = NULL;
    if (result >= 0 && msg.size && fd >= 0 && frames.data_available) {
        data = mmap(NULL, msg.size, PROT_READ, MAP_PRIVATE, fd, 0);
        if (data == MAP_FAILED) {
            result = -errno;
            data = NULL;
        }
    }
    if (msg.flags & CODEC_EOS || result < 0)
        codec->eos = true;
    pthread_mutex_unlock(&codec->lock);

    if (result >= 0 && changed && cb.size_changed)
        cb.size_changed(user, info.width, info.height);
    if (data) {
        DroidMediaCodecData decoded = {
            .data = {data, msg.size}, .ts = nanoseconds(msg.pts), .decoding_ts = nanoseconds(msg.dts),
            .sync = (msg.flags & CODEC_KEY) != 0, .codec_config = (msg.flags & CODEC_CONFIG) != 0,
        };
        frames.data_available(frame_user, &decoded);
        munmap(data, msg.size);
    }
    if (fd >= 0)
        close(fd);
    if (result < 0) {
        if (cb.error)
            cb.error(user, result);
        return DROID_MEDIA_CODEC_LOOP_ERROR;
    }
    if (msg.flags & CODEC_EOS) {
        if (cb.signal_eos)
            cb.signal_eos(user);
        return DROID_MEDIA_CODEC_LOOP_EOS;
    }
    return DROID_MEDIA_CODEC_LOOP_OK;
}

static void release_codec(DroidMediaCodec *codec)
{
    close(codec->socket);
    pthread_cond_destroy(&codec->ready);
    pthread_mutex_destroy(&codec->lock);
    free(codec);
}

static void *thread_main(void *state)
{
    DroidMediaCodec *codec = state;
    pthread_mutex_lock(&codec->lock);
    while (codec->running) {
        if (codec->eos) {
            // A flush wakes this worker for the next stream generation.
            pthread_cond_wait(&codec->ready, &codec->lock);
        } else {
            pthread_mutex_unlock(&codec->lock);
            droid_media_codec_loop(codec);
            pthread_mutex_lock(&codec->lock);
        }
    }
    codec->thread_started = false;
    bool release = codec->destroy_from_worker && !codec->stop_waiters;
    pthread_cond_broadcast(&codec->ready);
    pthread_mutex_unlock(&codec->lock);
    if (release)
        release_codec(codec);
    return NULL;
}

static bool start_worker(DroidMediaCodec *codec)
{
    pthread_attr_t attr;
    if (pthread_attr_init(&attr))
        return false;
    int result = pthread_attr_setdetachstate(&attr, PTHREAD_CREATE_DETACHED);
    if (!result)
        result = pthread_create(&codec->thread, &attr, thread_main, codec);
    pthread_attr_destroy(&attr);
    return result == 0;
}

static bool on_worker(const DroidMediaCodec *codec)
{
    return codec->thread_started && pthread_equal(codec->thread, pthread_self());
}

bool droid_media_codec_start(DroidMediaCodec *codec)
{
    pthread_mutex_lock(&codec->lock);
    if (codec->destroying || codec->stop_waiters) {
        pthread_mutex_unlock(&codec->lock);
        return false;
    }
    codec->running = true;
    if (!codec->external && !codec->thread_started) {
        codec->thread_started = start_worker(codec);
        if (!codec->thread_started)
            codec->running = false;
    }
    bool running = codec->running;
    pthread_mutex_unlock(&codec->lock);
    return running;
}

void droid_media_codec_stop(DroidMediaCodec *codec)
{
    pthread_mutex_lock(&codec->lock);
    codec->running = false;
    pthread_cond_broadcast(&codec->ready);
    if (on_worker(codec)) {
        pthread_mutex_unlock(&codec->lock);
        return;
    }
    codec->stop_waiters++;
    while (codec->thread_started)
        pthread_cond_wait(&codec->ready, &codec->lock);
    codec->stop_waiters--;
    bool release = codec->destroy_from_worker && !codec->stop_waiters;
    pthread_cond_broadcast(&codec->ready);
    pthread_mutex_unlock(&codec->lock);
    if (release)
        release_codec(codec);
}

void droid_media_codec_destroy(DroidMediaCodec *codec)
{
    if (!codec)
        return;
    pthread_mutex_lock(&codec->lock);
    if (codec->destroying) {
        pthread_mutex_unlock(&codec->lock);
        return;
    }
    codec->destroying = true;
    codec->running = false;
    pthread_cond_broadcast(&codec->ready);
    if (on_worker(codec)) {
        // The callback returns through the output loop before the worker frees it.
        codec->destroy_from_worker = true;
        pthread_mutex_unlock(&codec->lock);
        return;
    }
    while (codec->thread_started || codec->stop_waiters)
        pthread_cond_wait(&codec->ready, &codec->lock);
    pthread_mutex_unlock(&codec->lock);
    release_codec(codec);
}

void droid_media_codec_queue(DroidMediaCodec *codec, DroidMediaCodecData *data,
                            DroidMediaBufferCallbacks *cb)
{
    struct codec_msg packet = {.op = CODEC_PUSH, .size = (uint32_t)data->data.size,
        .pts = data->ts, .dts = data->decoding_ts, .flags = data->sync ? CODEC_KEY : 0};
    int fd = data->data.size > 0 ? codec_memfd(data->data.data, data->data.size) : -EINVAL;
    if (cb && cb->unref)
        cb->unref(cb->data);
    pthread_mutex_lock(&codec->lock);
    int result = fd;
    if (fd >= 0) {
        unsigned int generation = codec->generation;
        for (unsigned int attempt = 0; attempt < 250 && codec->running &&
             generation == codec->generation; attempt++) {
            struct codec_msg msg = packet;
            int output;
            result = codec_exchange(codec->socket, &msg, fd, &output);
            if (output >= 0)
                close(output);
            if (result != -EAGAIN)
                break;
            codec->work = true;
            pthread_cond_broadcast(&codec->ready);
            tick(&codec->ready, &codec->lock);
        }
        close(fd);
        if (generation != codec->generation || !codec->running)
            result = 0;
    }
    if (result < 0)
        codec->error = result;
    codec->work = true;
    pthread_cond_broadcast(&codec->ready);
    pthread_mutex_unlock(&codec->lock);
}

void droid_media_codec_drain(DroidMediaCodec *codec)
{
    pthread_mutex_lock(&codec->lock);
    codec->error = request(codec, &(struct codec_msg){.op = CODEC_DRAIN});
    codec->work = true;
    pthread_cond_broadcast(&codec->ready);
    pthread_mutex_unlock(&codec->lock);
}

void droid_media_codec_flush(DroidMediaCodec *codec)
{
    pthread_mutex_lock(&codec->lock);
    codec->generation++;
    codec->error = request(codec, &(struct codec_msg){.op = CODEC_FLUSH});
    codec->work = codec->error != 0;
    codec->eos = false;
    pthread_cond_broadcast(&codec->ready);
    pthread_mutex_unlock(&codec->lock);
}

bool droid_media_codec_set_video_encoder_bitrate(DroidMediaCodec *codec, int32_t bitrate)
{
    pthread_mutex_lock(&codec->lock);
    int result = request(codec, &(struct codec_msg){.op = CODEC_BITRATE, .bitrate = bitrate});
    pthread_mutex_unlock(&codec->lock);
    return result == 0;
}

void droid_media_codec_get_output_info(DroidMediaCodec *codec, DroidMediaCodecMetaData *info,
                                      DroidMediaRect *crop)
{
    pthread_mutex_lock(&codec->lock);
    *info = codec->output;
    if (crop)
        *crop = (DroidMediaRect){.right = info->width, .bottom = info->height};
    pthread_mutex_unlock(&codec->lock);
}
