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
};

static atomic_uint refs;
static atomic_uint live_voice;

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
    assert(atomic_fetch_sub(&refs, 1) > 0);
}

static bool pair_ok(const struct pal_device *dev, bool speaker)
{
    return dev[0].id == (speaker ? PAL_DEVICE_IN_SPEAKER_MIC : PAL_DEVICE_IN_HANDSET_MIC) &&
           dev[1].id == (speaker ? PAL_DEVICE_OUT_SPEAKER : PAL_DEVICE_OUT_HANDSET) &&
           dev[0].config.sample_rate == 48000 && dev[1].config.sample_rate == 48000 &&
           dev[0].config.bit_width == 16 && dev[1].config.bit_width == 16 &&
           dev[0].config.ch_info.channels == 1 && dev[1].config.ch_info.channels == 2 &&
           dev[0].config.ch_info.ch_map[0] == PAL_CHMAP_CHANNEL_FL &&
           dev[1].config.ch_info.ch_map[0] == PAL_CHMAP_CHANNEL_FL &&
           dev[1].config.ch_info.ch_map[1] == PAL_CHMAP_CHANNEL_FR &&
           dev[0].config.aud_fmt_id == PAL_AUDIO_FMT_PCM_S16_LE &&
           dev[1].config.aud_fmt_id == PAL_AUDIO_FMT_PCM_S16_LE;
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
        bool speaker = dev[1].id == PAL_DEVICE_OUT_SPEAKER;
        assert(atomic_fetch_add(&live_voice, 1) == 0);
        assert(atomic_load(&refs) == 2 && attrs->direction == PAL_AUDIO_INPUT_OUTPUT && count == 2);
        assert(vsid == 0x11C05000 || vsid == 0x11DC5000);
        assert(attrs->info.voice_call_info.tty_mode == PAL_TTY_OFF && pair_ok(dev, speaker));
        assert(memcmp(&attrs->in_media_config, &dev[0].config, sizeof(dev[0].config)) == 0);
        assert(memcmp(&attrs->out_media_config, &dev[1].config, sizeof(dev[1].config)) == 0);
        log_pal("VOICE_OPEN %08X %s pid=%ld\n", vsid, speaker ? "speaker" : "handset", (long) getpid());
    } else {
        assert(count == 1 && attrs->type == PAL_STREAM_DEEP_BUFFER && dev[0].id == PAL_DEVICE_OUT_SPEAKER);
        log_pal("MEDIA_OPEN pid=%ld\n", (long) getpid());
    }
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
    bool speaker = dev[1].id == PAL_DEVICE_OUT_SPEAKER;
    assert(s->voice && s->started && count == 2 && pair_ok(dev, speaker));
    log_pal("VOICE_ROUTE %s\n", speaker ? "speaker" : "handset");
    return 0;
}

int32_t pal_stream_set_buffer_size(pal_stream_handle_t *handle,
                                   pal_buffer_config_t *in, pal_buffer_config_t *out)
{
    const struct stream *s = (const void *) handle;
    assert(!s->voice && (!in != !out));
    return 0;
}

ssize_t pal_stream_write(pal_stream_handle_t *handle, struct pal_buffer *buffer)
{
    struct stream *s = (void *) handle;
    struct timespec duration = { .tv_nsec = (long) (1000000000ull * buffer->size / (48000 * 4)) };
    assert(!s->voice);
    nanosleep(&duration, NULL);
    if (s->writes++ % 10 == 0)
        log_pal("MEDIA_WRITE bytes=%zu voice=%u\n", buffer->size, atomic_load(&live_voice));
    return (ssize_t) buffer->size;
}

ssize_t pal_stream_read(pal_stream_handle_t *handle, struct pal_buffer *buffer)
{
    (void) handle;
    memset(buffer->buffer, 0, buffer->size);
    return (ssize_t) buffer->size;
}
