// ALSA PCM for the UKee AudioReach virtual frontends. PAL selects the graph
// and programs both board mixers from the vendor XML for the selected device.
#define _GNU_SOURCE
#include <alsa/asoundlib.h>
#include <alsa/pcm_external.h>
#include <dlfcn.h>
#include <errno.h>
#include <poll.h>
#include <pthread.h>
#include <stddef.h>
#include <stdint.h>
#include <string.h>
#include <sys/eventfd.h>
#include <unistd.h>
#include "PalApi.h"

// AArch64 ABI of the UKee libpal.so shipped alongside this plugin.
_Static_assert(sizeof(struct pal_device) == 348 &&
               offsetof(struct pal_device, id) == 0 &&
               offsetof(struct pal_device, config) == 4 &&
               offsetof(struct pal_device, custom_config) == 92, "PAL device ABI");
_Static_assert(sizeof(struct pal_stream_attributes) == 224 &&
               offsetof(struct pal_stream_attributes, direction) == 52 &&
               offsetof(struct pal_stream_attributes, in_media_config) == 56 &&
               offsetof(struct pal_stream_attributes, out_media_config) == 136, "PAL stream ABI");

static pthread_mutex_t lifecycle_lock = PTHREAD_MUTEX_INITIALIZER;
static pthread_once_t pal_once = PTHREAD_ONCE_INIT;
static int init_status;

static void initialize_pal(void)
{
    // ALSA may dlclose the PCM module between probes. Keep its once state
    // and PAL dependency resident even if the first initialization fails.
    Dl_info module;
    if (!dladdr(&pal_once, &module) ||
        !dlopen(module.dli_fname, RTLD_NOW | RTLD_NOLOAD)) {
        init_status = -ENOENT;
        return;
    }
    init_status = pal_init();
    // PAL owns joinable C++ threads. Join them once at normal process exit.
    if (!init_status && atexit(pal_deinit) != 0) {
        pal_deinit();
        init_status = -ENOMEM;
    }
}

struct endpoint {
    snd_pcm_ioplug_t io;
    pal_device_id_t device;
    pal_stream_handle_t *stream;
    pthread_t thread;
    pthread_mutex_t lock;
    pthread_cond_t changed;
    uint8_t *ring;
    uint8_t *bounce;
    size_t queued, hw, app;
    snd_pcm_uframes_t position, boundary, avail_min;
    int wake, signaled, running, error;
};

static size_t minimum(size_t a, size_t b) { return a < b ? a : b; }

static int is_ready_locked(struct endpoint *ep)
{
    if (ep->error) return 1;
    if (!ep->running) return ep->io.stream == SND_PCM_STREAM_PLAYBACK;
    snd_pcm_ioplug_t *io = &ep->io;
    size_t min_frames = ep->avail_min ? ep->avail_min : io->period_size;
    if (min_frames > io->buffer_size) min_frames = io->buffer_size;
    if (!min_frames) min_frames = 1;
    if (io->stream == SND_PCM_STREAM_PLAYBACK)
        return (io->buffer_size - ep->queued) >= min_frames;
    return ep->queued >= min_frames;
}

static void update_wake_locked(struct endpoint *ep)
{
    int want = is_ready_locked(ep);
    if (want && !ep->signaled) {
        uint64_t one = 1;
        if (write(ep->wake, &one, sizeof(one)) == (ssize_t)sizeof(one) || errno == EAGAIN)
            ep->signaled = 1;
    } else if (!want && ep->signaled) {
        uint64_t dummy;
        while (read(ep->wake, &dummy, sizeof(dummy)) == (ssize_t)sizeof(dummy)) {}
        ep->signaled = 0;
    }
}

static void *pump(void *arg)
{
    struct endpoint *ep = arg;
    snd_pcm_ioplug_t *io = &ep->io;
    const int output = io->stream == SND_PCM_STREAM_PLAYBACK;
    const size_t stride = io->channels * sizeof(int16_t);
    pthread_mutex_lock(&ep->lock);
    while (ep->running) {
        size_t available = output ? ep->queued : io->buffer_size - ep->queued;
        if (!available) {
            update_wake_locked(ep);
            pthread_cond_wait(&ep->changed, &ep->lock);
            continue;
        }
        size_t frames = minimum(available, io->period_size);
        if (output) {
            size_t first = minimum(frames, io->buffer_size - ep->hw);
            memcpy(ep->bounce, ep->ring + ep->hw * stride, first * stride);
            if (frames > first)
                memcpy(ep->bounce + first * stride, ep->ring, (frames - first) * stride);
        }
        struct pal_buffer buf = { .buffer = ep->bounce, .size = frames * stride };
        pthread_mutex_unlock(&ep->lock);
        ssize_t bytes = output ? pal_stream_write(ep->stream, &buf) : pal_stream_read(ep->stream, &buf);
        pthread_mutex_lock(&ep->lock);
        if (!ep->running) break;
        if (bytes <= 0 || (size_t)bytes > frames * stride || bytes % stride) {
            ep->error = bytes < 0 ? (int)bytes : -EIO;
        } else {
            frames = bytes / stride;
            if (!output) {
                size_t first = minimum(frames, io->buffer_size - ep->hw);
                memcpy(ep->ring + ep->hw * stride, ep->bounce, first * stride);
                if (frames > first)
                    memcpy(ep->ring, ep->bounce + first * stride, (frames - first) * stride);
            }
            ep->hw = (ep->hw + frames) % io->buffer_size;
            ep->position = (ep->position + frames) % ep->boundary;
            if (output) ep->queued -= frames;
            else ep->queued += frames;
        }
        update_wake_locked(ep);
        pthread_cond_broadcast(&ep->changed);
        if (ep->error) break;
    }
    update_wake_locked(ep);
    pthread_mutex_unlock(&ep->lock);
    return NULL;
}

static int start(snd_pcm_ioplug_t *io)
{
    struct endpoint *ep = io->private_data;
    int rc = 0;
    pthread_mutex_lock(&lifecycle_lock);
    if (!ep->running) {
        rc = ep->stream ? pal_stream_start(ep->stream) : -EBADFD;
        if (!rc) {
            pthread_mutex_lock(&ep->lock);
            ep->running = 1;
            update_wake_locked(ep);
            pthread_mutex_unlock(&ep->lock);
            rc = pthread_create(&ep->thread, NULL, pump, ep);
            if (rc) {
                pthread_mutex_lock(&ep->lock);
                ep->running = 0;
                update_wake_locked(ep);
                pthread_mutex_unlock(&ep->lock);
                pal_stream_stop(ep->stream);
            }
        }
    }
    pthread_mutex_unlock(&lifecycle_lock);
    return rc > 0 ? -rc : rc;
}

// The pump takes only ep->lock. Stop can interrupt PAL I/O before joining.
static int stop_locked(struct endpoint *ep)
{
    if (!ep->running) return 0;
    pthread_mutex_lock(&ep->lock);
    ep->running = 0;
    update_wake_locked(ep);
    pthread_cond_signal(&ep->changed);
    pthread_mutex_unlock(&ep->lock);
    int rc = pal_stream_stop(ep->stream);
    pthread_join(ep->thread, NULL);
    return rc;
}

static int stop(snd_pcm_ioplug_t *io)
{
    pthread_mutex_lock(&lifecycle_lock);
    int rc = stop_locked(io->private_data);
    pthread_mutex_unlock(&lifecycle_lock);
    return rc > 0 ? -rc : rc;
}

static int release_locked(struct endpoint *ep)
{
    int rc = stop_locked(ep);
    if (ep->stream) {
        int close_rc = pal_stream_close(ep->stream);
        ep->stream = NULL;
        if (!rc) rc = close_rc;
    }
    free(ep->ring);
    ep->ring = NULL;
    free(ep->bounce);
    ep->bounce = NULL;
    return rc;
}

static int release(snd_pcm_ioplug_t *io)
{
    pthread_mutex_lock(&lifecycle_lock);
    int rc = release_locked(io->private_data);
    pthread_mutex_unlock(&lifecycle_lock);
    return rc > 0 ? -rc : rc;
}

static int prepare_locked(snd_pcm_ioplug_t *io)
{
    struct endpoint *ep = io->private_data;
    int rc = release_locked(ep);
    if (rc) return rc;
    pthread_once(&pal_once, initialize_pal);
    if (init_status) return init_status;
    pthread_mutex_lock(&ep->lock);
    ep->hw = ep->app = ep->queued = ep->position = 0;
    if (!ep->avail_min || ep->avail_min > io->buffer_size)
        ep->avail_min = io->period_size;
    ep->error = 0;
    update_wake_locked(ep);
    pthread_mutex_unlock(&ep->lock);
    const int output = io->stream == SND_PCM_STREAM_PLAYBACK;
    struct pal_device device = { .id = ep->device };
    /* The PCM front end stays S16_LE. PAL independently applies the
     * ResourceManager device profile, including the wired 24-bit RX backend. */
    device.config.sample_rate = io->rate;
    device.config.bit_width = 16;
    device.config.aud_fmt_id = PAL_AUDIO_FMT_PCM_S16_LE;
    device.config.ch_info.channels = io->channels;
    device.config.ch_info.ch_map[0] = PAL_CHMAP_CHANNEL_FL;
    if (io->channels == 2)
        device.config.ch_info.ch_map[1] = PAL_CHMAP_CHANNEL_FR;
    struct pal_stream_attributes attrs = { .type = PAL_STREAM_DEEP_BUFFER,
        .direction = output ? PAL_AUDIO_OUTPUT : PAL_AUDIO_INPUT };
    if (output) attrs.out_media_config = device.config;
    else attrs.in_media_config = device.config;
    pal_stream_handle_t *stream = NULL;
    rc = pal_stream_open(&attrs, 1, &device, 0, NULL, NULL, 0, &stream);
    if (rc || !stream) return rc ? rc : -EIO;
    pal_buffer_config_t buffer = { .buf_count = io->buffer_size / io->period_size,
        .buf_size = io->period_size * io->channels * sizeof(int16_t) };
    rc = pal_stream_set_buffer_size(stream, output ? NULL : &buffer, output ? &buffer : NULL);
    if (!rc) {
        ep->ring = calloc(io->buffer_size, io->channels * sizeof(int16_t));
        ep->bounce = calloc(io->period_size, io->channels * sizeof(int16_t));
        if (!ep->ring || !ep->bounce) rc = -ENOMEM;
    }
    if (rc) {
        free(ep->ring);
        ep->ring = NULL;
        free(ep->bounce);
        ep->bounce = NULL;
        pal_stream_close(stream);
        return rc;
    }
    ep->stream = stream;
    return 0;
}

static int prepare(snd_pcm_ioplug_t *io)
{
    pthread_mutex_lock(&lifecycle_lock);
    int rc = prepare_locked(io);
    pthread_mutex_unlock(&lifecycle_lock);
    return rc > 0 ? -rc : rc;
}

static snd_pcm_sframes_t pointer(snd_pcm_ioplug_t *io)
{
    struct endpoint *ep = io->private_data;
    pthread_mutex_lock(&ep->lock);
    snd_pcm_sframes_t pos = ep->error ? ep->error : (snd_pcm_sframes_t)ep->position;
    pthread_mutex_unlock(&ep->lock);
    return pos;
}

static int delay(snd_pcm_ioplug_t *io, snd_pcm_sframes_t *delayp)
{
    struct endpoint *ep = io->private_data;
    pthread_mutex_lock(&ep->lock);
    *delayp = (snd_pcm_sframes_t)ep->queued;
    pthread_mutex_unlock(&ep->lock);
    return 0;
}

static snd_pcm_sframes_t transfer(snd_pcm_ioplug_t *io, const snd_pcm_channel_area_t *areas,
                                  snd_pcm_uframes_t offset, snd_pcm_uframes_t frames)
{
    struct endpoint *ep = io->private_data;
    const size_t stride = io->channels * sizeof(int16_t);
    uint8_t *user = (uint8_t *)areas[0].addr + areas[0].first / 8 + offset * stride;
    const int output = io->stream == SND_PCM_STREAM_PLAYBACK;
    pthread_mutex_lock(&ep->lock);
    frames = minimum(frames, output ? io->buffer_size - ep->queued : ep->queued);
    size_t first = minimum(frames, io->buffer_size - ep->app);
    if (output) {
        memcpy(ep->ring + ep->app * stride, user, first * stride);
        memcpy(ep->ring, user + first * stride, (frames - first) * stride);
        ep->queued += frames;
    } else {
        memcpy(user, ep->ring + ep->app * stride, first * stride);
        memcpy(user + first * stride, ep->ring, (frames - first) * stride);
        ep->queued -= frames;
    }
    ep->app = (ep->app + frames) % io->buffer_size;
    update_wake_locked(ep);
    pthread_cond_signal(&ep->changed);
    int error = ep->error;
    pthread_mutex_unlock(&ep->lock);
    return error ? error : (snd_pcm_sframes_t)frames;
}

static int sw_params(snd_pcm_ioplug_t *io, snd_pcm_sw_params_t *params)
{
    struct endpoint *ep = io->private_data;
    pthread_mutex_lock(&ep->lock);
    int rc = snd_pcm_sw_params_get_boundary(params, &ep->boundary);
    if (!rc) {
        snd_pcm_uframes_t avail_min = 0;
        if (snd_pcm_sw_params_get_avail_min(params, &avail_min) == 0 && avail_min > 0)
            ep->avail_min = avail_min;
    }
    update_wake_locked(ep);
    pthread_mutex_unlock(&ep->lock);
    return rc;
}

static int revents(snd_pcm_ioplug_t *io, struct pollfd *pfd, unsigned int n, unsigned short *out)
{
    struct endpoint *ep = io->private_data;
    if (n != 1) return -EINVAL;
    *out = pfd->revents & (POLLERR | POLLHUP | POLLNVAL);
    pthread_mutex_lock(&ep->lock);
    update_wake_locked(ep);
    int err = ep->error;
    int ready = is_ready_locked(ep);
    pthread_mutex_unlock(&ep->lock);
    if (err)
        *out |= POLLERR;
    else if (ready)
        *out |= io->stream == SND_PCM_STREAM_PLAYBACK ? POLLOUT : POLLIN;
    return 0;
}

static int close_endpoint(snd_pcm_ioplug_t *io)
{
    struct endpoint *ep = io->private_data;
    int rc = release(io);
    close(ep->wake);
    pthread_cond_destroy(&ep->changed);
    pthread_mutex_destroy(&ep->lock);
    free(ep);
    return rc;
}

static const snd_pcm_ioplug_callback_t callbacks = {
    .start = start, .stop = stop, .prepare = prepare, .hw_free = release,
    .sw_params = sw_params, .pointer = pointer, .delay = delay,
    .transfer = transfer, .poll_revents = revents, .close = close_endpoint
};

SND_PCM_PLUGIN_DEFINE_FUNC(marble_pal)
{
    (void)root;
    static const struct {
        const char *name;
        snd_pcm_stream_t direction;
        pal_device_id_t device;
    } routes[] = {
        { "speaker", SND_PCM_STREAM_PLAYBACK, PAL_DEVICE_OUT_SPEAKER },
        { "headphones", SND_PCM_STREAM_PLAYBACK, PAL_DEVICE_OUT_WIRED_HEADPHONE },
        { "headset", SND_PCM_STREAM_PLAYBACK, PAL_DEVICE_OUT_WIRED_HEADSET },
        { "handset_mic", SND_PCM_STREAM_CAPTURE, PAL_DEVICE_IN_HANDSET_MIC },
        { "headset_mic", SND_PCM_STREAM_CAPTURE, PAL_DEVICE_IN_WIRED_HEADSET },
    };
    const char *route = stream == SND_PCM_STREAM_PLAYBACK ? "speaker" : "handset_mic";
    snd_config_t *value;
    int rc = snd_config_search(conf, "route", &value);
    if (rc != -ENOENT && (rc < 0 || snd_config_get_string(value, &route) < 0))
        return -EINVAL;

    pal_device_id_t device = PAL_DEVICE_NONE;
    for (size_t i = 0; i < sizeof(routes) / sizeof(routes[0]); i++) {
        if (routes[i].direction == stream && !strcmp(routes[i].name, route)) {
            device = routes[i].device;
            break;
        }
    }
    if (device == PAL_DEVICE_NONE)
        return -EINVAL;
    const unsigned int channels = device == PAL_DEVICE_IN_WIRED_HEADSET ? 1 : 2;
    struct endpoint *ep = calloc(1, sizeof(*ep));
    if (!ep) return -ENOMEM;
    ep->device = device;
    ep->wake = eventfd(0, EFD_NONBLOCK | EFD_CLOEXEC);
    if (ep->wake < 0) { int rc = -errno; free(ep); return rc; }
    pthread_mutex_init(&ep->lock, NULL);
    pthread_cond_init(&ep->changed, NULL);
    ep->io.version = SND_PCM_IOPLUG_VERSION;
    ep->io.flags = SND_PCM_IOPLUG_FLAG_BOUNDARY_WA;
    ep->io.name = "Marble AudioReach";
    ep->io.poll_fd = ep->wake;
    ep->io.poll_events = POLLIN;
    ep->io.callback = &callbacks;
    ep->io.private_data = ep;
    rc = snd_pcm_ioplug_create(&ep->io, name, stream, mode);
    if (rc < 0) { close_endpoint(&ep->io); return rc; }
    const unsigned int access = SND_PCM_ACCESS_RW_INTERLEAVED, format = SND_PCM_FORMAT_S16_LE;
    const unsigned int period_bytes[] = { 960, 1920, 3840, 4800, 7680, 9600, 19200 };
    if ((rc = snd_pcm_ioplug_set_param_list(&ep->io, SND_PCM_IOPLUG_HW_ACCESS, 1, &access)) < 0 ||
        (rc = snd_pcm_ioplug_set_param_list(&ep->io, SND_PCM_IOPLUG_HW_FORMAT, 1, &format)) < 0 ||
        (rc = snd_pcm_ioplug_set_param_minmax(&ep->io, SND_PCM_IOPLUG_HW_CHANNELS, channels, channels)) < 0 ||
        (rc = snd_pcm_ioplug_set_param_minmax(&ep->io, SND_PCM_IOPLUG_HW_RATE, 48000, 48000)) < 0 ||
        (rc = snd_pcm_ioplug_set_param_list(&ep->io, SND_PCM_IOPLUG_HW_PERIOD_BYTES,
            sizeof(period_bytes) / sizeof(period_bytes[0]), period_bytes)) < 0 ||
        (rc = snd_pcm_ioplug_set_param_minmax(&ep->io, SND_PCM_IOPLUG_HW_PERIODS, 2, 8)) < 0) {
        snd_pcm_ioplug_delete(&ep->io);
        return rc;
    }
    *pcmp = ep->io.pcm;
    return 0;
}
SND_PCM_PLUGIN_SYMBOL(marble_pal);
