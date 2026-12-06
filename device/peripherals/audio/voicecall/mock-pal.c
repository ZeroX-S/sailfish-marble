#include <assert.h>
#include <fcntl.h>
#include <stdarg.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

#include <PalApi.h>

struct stream {
    bool voice;
    bool started;
    unsigned writes;
    unsigned reads;
    unsigned frame_bytes;
    const char *route;
};

static atomic_uint refs;
static atomic_uint live_voice;
static atomic_uint live_streams;

static void log_pal(const char *format, ...)
{
    const char *path = getenv("MARBLE_PAL_TRACE");
    char line[160];
    va_list args;
    va_start(args, format);
    int length = vsnprintf(line, sizeof(line), format, args);
    va_end(args);
    assert(path && length > 0 && (size_t) length < sizeof(line));
    int fd = open(path, O_WRONLY | O_APPEND | O_CREAT, 0644);
    assert(fd >= 0 && write(fd, line, (size_t) length) == length);
    close(fd);
}

int32_t pal_init(void)
{
    unsigned count = atomic_fetch_add(&refs, 1) + 1;
    log_pal("PAL_INIT pid=%ld refs=%u\n", (long) getpid(), count);
    return 0;
}

void pal_deinit(void)
{
    unsigned count = atomic_fetch_sub(&refs, 1);
    assert(count > 0);
    if (count == 1) {
        assert(atomic_load(&live_streams) == 0);
        log_pal("PAL_CLEAN pid=%ld\n", (long) getpid());
    }
}

static const char *pair_name(const struct pal_device *dev)
{
    const char *name = NULL;
    if (dev[0].id == PAL_DEVICE_IN_HANDSET_MIC && dev[1].id == PAL_DEVICE_OUT_HANDSET)
        name = "handset";
    if (dev[0].id == PAL_DEVICE_IN_SPEAKER_MIC && dev[1].id == PAL_DEVICE_OUT_SPEAKER)
        name = "speaker";
    if (dev[0].id == PAL_DEVICE_IN_WIRED_HEADSET && dev[1].id == PAL_DEVICE_OUT_WIRED_HEADSET)
        name = "wired_headset";
    if (dev[0].id == PAL_DEVICE_IN_HANDSET_MIC && dev[1].id == PAL_DEVICE_OUT_WIRED_HEADPHONE)
        name = "wired_headphone";
    assert(name &&
           dev[0].config.sample_rate == 48000 && dev[1].config.sample_rate == 48000 &&
           dev[0].config.bit_width == 16 && dev[1].config.bit_width == 16 &&
           dev[0].config.ch_info.channels == 1 && dev[1].config.ch_info.channels == 2 &&
           dev[0].config.ch_info.ch_map[0] == PAL_CHMAP_CHANNEL_FL &&
           dev[1].config.ch_info.ch_map[0] == PAL_CHMAP_CHANNEL_FL &&
           dev[1].config.ch_info.ch_map[1] == PAL_CHMAP_CHANNEL_FR &&
           dev[0].config.aud_fmt_id == PAL_AUDIO_FMT_PCM_S16_LE &&
           dev[1].config.aud_fmt_id == PAL_AUDIO_FMT_PCM_S16_LE);
    return name;
}

int32_t pal_stream_open(struct pal_stream_attributes *attrs, uint32_t count,
                        struct pal_device *dev, uint32_t mods, struct modifier_kv *mod,
                        pal_stream_callback cb, uint64_t cookie, pal_stream_handle_t **handle)
{
    assert(atomic_load(&refs) && !mods && !mod && !cb && !cookie);
    struct stream *s = calloc(1, sizeof(*s));
    assert(s);
    s->voice = attrs->type == PAL_STREAM_VOICE_CALL;
    if (s->voice) {
        uint32_t vsid = attrs->info.voice_call_info.VSID;
        assert(atomic_fetch_add(&live_voice, 1) == 0);
        assert(atomic_load(&refs) == 2 && attrs->direction == PAL_AUDIO_INPUT_OUTPUT && count == 2);
        assert(vsid == 0x11C05000 || vsid == 0x11DC5000);
        assert(attrs->info.voice_call_info.tty_mode == PAL_TTY_OFF);
        assert(memcmp(&attrs->in_media_config, &dev[0].config, sizeof(dev[0].config)) == 0);
        assert(memcmp(&attrs->out_media_config, &dev[1].config, sizeof(dev[1].config)) == 0);
        log_pal("VOICE_OPEN %08X %s pid=%ld tx=%d rx=%d\n",
                vsid, pair_name(dev), (long) getpid(), dev[0].id, dev[1].id);
    } else {
        assert(count == 1 && attrs->type == PAL_STREAM_DEEP_BUFFER);
        bool output = attrs->direction == PAL_AUDIO_OUTPUT;
        const struct pal_media_config *config = output ? &attrs->out_media_config : &attrs->in_media_config;
        assert(output || attrs->direction == PAL_AUDIO_INPUT);
        switch (dev[0].id) {
            case PAL_DEVICE_OUT_SPEAKER: assert(output); s->route = "speaker"; break;
            case PAL_DEVICE_OUT_WIRED_HEADPHONE: assert(output); s->route = "headphones"; break;
            case PAL_DEVICE_OUT_WIRED_HEADSET: assert(output); s->route = "headset"; break;
            case PAL_DEVICE_IN_HANDSET_MIC: assert(!output); s->route = "handset_mic"; break;
            case PAL_DEVICE_IN_WIRED_HEADSET: assert(!output); s->route = "headset_mic"; break;
            default: abort();
        }
        unsigned channels = dev[0].id == PAL_DEVICE_IN_WIRED_HEADSET ? 1 : 2;
        assert(config->sample_rate == 48000 && config->aud_fmt_id == PAL_AUDIO_FMT_PCM_S16_LE);
        assert(config->bit_width == 16 && config->ch_info.channels == channels);
        assert(config->ch_info.ch_map[0] == PAL_CHMAP_CHANNEL_FL);
        assert(channels == 1 || config->ch_info.ch_map[1] == PAL_CHMAP_CHANNEL_FR);
        assert(memcmp(config, &dev[0].config, sizeof(*config)) == 0);
        s->frame_bytes = channels * 2;
        log_pal("MEDIA_OPEN route=%s device=%d rate=48000 width=16 ch=%u pid=%ld\n",
                s->route, dev[0].id, channels, (long) getpid());
    }
    atomic_fetch_add(&live_streams, 1);
    *handle = (pal_stream_handle_t *) s;
    return 0;
}

int32_t pal_stream_start(pal_stream_handle_t *handle)
{
    struct stream *s = (void *) handle;
    assert(!s->started);
    s->started = true;
    log_pal("%s_START\n", s->voice ? "VOICE" : "MEDIA");
    return 0;
}

int32_t pal_stream_stop(pal_stream_handle_t *handle)
{
    struct stream *s = (void *) handle;
    assert(s->started);
    s->started = false;
    log_pal("%s_STOP\n", s->voice ? "VOICE" : "MEDIA");
    return 0;
}

int32_t pal_stream_close(pal_stream_handle_t *handle)
{
    struct stream *s = (void *) handle;
    assert(!s->started);
    if (s->voice)
        assert(atomic_fetch_sub(&live_voice, 1) == 1);
    log_pal("%s_CLOSE\n", s->voice ? "VOICE" : "MEDIA");
    free(s);
    assert(atomic_fetch_sub(&live_streams, 1) > 0);
    return 0;
}

int32_t pal_stream_set_volume(pal_stream_handle_t *handle, struct pal_volume_data *volume)
{
    const struct stream *s = (const void *) handle;
    assert(s->voice && volume->no_of_volpair == 1 && volume->volume_pair[0].channel_mask == 1);
    assert(volume->volume_pair[0].vol >= 0.0f && volume->volume_pair[0].vol <= 1.0f);
    log_pal("VOICE_VOLUME %.3f\n", (double) volume->volume_pair[0].vol);
    return 0;
}

int32_t pal_stream_set_mute(pal_stream_handle_t *handle, bool mute)
{
    const struct stream *s = (const void *) handle;
    assert(s->voice && s->started);
    log_pal("VOICE_MUTE %d\n", mute);
    return 0;
}

int32_t pal_stream_set_device(pal_stream_handle_t *handle, uint32_t count, struct pal_device *dev)
{
    const struct stream *s = (const void *) handle;
    assert(s->voice && s->started && count == 2);
    log_pal("VOICE_ROUTE %s tx=%d rx=%d\n", pair_name(dev), dev[0].id, dev[1].id);
    return 0;
}

int32_t pal_stream_set_buffer_size(pal_stream_handle_t *handle,
                                   pal_buffer_config_t *in, pal_buffer_config_t *out)
{
    const struct stream *s = (const void *) handle;
    assert(!s->voice && (!in != !out));
    return 0;
}

static void pace(const struct stream *s, size_t bytes)
{
    uint64_t ns = 1000000000ull * bytes / (48000 * s->frame_bytes);
    struct timespec duration = { .tv_sec = ns / 1000000000, .tv_nsec = ns % 1000000000 };
    nanosleep(&duration, NULL);
}

ssize_t pal_stream_write(pal_stream_handle_t *handle, struct pal_buffer *buffer)
{
    struct stream *s = (void *) handle;
    assert(!s->voice);
    pace(s, buffer->size);
    if (s->writes++ % 10 == 0)
        log_pal("MEDIA_WRITE bytes=%zu voice=%u route=%s\n",
                buffer->size, atomic_load(&live_voice), s->route);
    return (ssize_t) buffer->size;
}

ssize_t pal_stream_read(pal_stream_handle_t *handle, struct pal_buffer *buffer)
{
    struct stream *s = (void *) handle;
    assert(!s->voice);
    pace(s, buffer->size);
    memset(buffer->buffer, 0, buffer->size);
    if (s->reads++ % 10 == 0)
        log_pal("MEDIA_READ bytes=%zu route=%s\n", buffer->size, s->route);
    return (ssize_t) buffer->size;
}
