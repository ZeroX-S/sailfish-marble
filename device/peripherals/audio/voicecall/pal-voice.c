#include <dlfcn.h>
#include <errno.h>
#include <stddef.h>
#include <stdlib.h>

#include <pulsecore/log.h>
#include "pal-voice.h"

_Static_assert(sizeof(struct pal_device) == 348 && offsetof(struct pal_device, config) == 4,
               "Marble PAL device ABI");
_Static_assert(sizeof(struct pal_stream_attributes) == 224 &&
               offsetof(struct pal_stream_attributes, direction) == 52 &&
               offsetof(struct pal_stream_attributes, in_media_config) == 56 &&
               offsetof(struct pal_stream_attributes, out_media_config) == 136,
               "Marble PAL stream ABI");
_Static_assert(PAL_STREAM_VOICE_CALL == 14 && VOICEMMODE1 == 0x11C05000 && VOICEMMODE2 == 0x11DC5000,
               "Marble voice ABI");

/* Both PAL clients hold their own reference to the same DSO. As in the P1
 * ioplug, keep the reference until process exit. The native PAL caches Stream::rm
 * across deinit, so dropping its last ref on module unload is unsafe. */
static int acquire_pal(void)
{
    static bool attempted;
    static int status;
    Dl_info self;

    if (attempted)
        return status;
    attempted = true;
    if (!dladdr(&attempted, &self) || !dlopen(self.dli_fname, RTLD_NOW | RTLD_NOLOAD)) {
        status = -EIO;
        return status;
    }

    status = pal_init();
    if (status) {
        /* This build increments its refcount even when initialization fails. */
        pal_deinit();
    } else if (atexit(pal_deinit)) {
        pal_deinit();
        status = -EIO;
    }
    return status;
}

/* Match AudioVoice::VoiceStart. ResourceManager chooses the BE channel map and
 * format from the device profile separately from these hostless FE settings. */
static void fill_pair(struct pal_device devices[2], enum marble_voice_route route)
{
    static const pal_device_id_t pairs[][2] = {
        [MARBLE_VOICE_EARPIECE] = { PAL_DEVICE_IN_HANDSET_MIC, PAL_DEVICE_OUT_HANDSET },
        [MARBLE_VOICE_SPEAKERPHONE] = { PAL_DEVICE_IN_SPEAKER_MIC, PAL_DEVICE_OUT_SPEAKER },
        [MARBLE_VOICE_WIRED_HEADPHONE] = { PAL_DEVICE_IN_HANDSET_MIC, PAL_DEVICE_OUT_WIRED_HEADPHONE },
        [MARBLE_VOICE_WIRED_HEADSET] = { PAL_DEVICE_IN_WIRED_HEADSET, PAL_DEVICE_OUT_WIRED_HEADSET },
    };
    devices[0] = (struct pal_device) {
        .id = pairs[route][0],
        .config = {
            .sample_rate = 48000, .bit_width = 16, .aud_fmt_id = PAL_AUDIO_FMT_PCM_S16_LE,
            .ch_info = { .channels = 1, .ch_map = { PAL_CHMAP_CHANNEL_FL } },
        },
    };
    devices[1] = (struct pal_device) {
        .id = pairs[route][1],
        .config = {
            .sample_rate = 48000, .bit_width = 16, .aud_fmt_id = PAL_AUDIO_FMT_PCM_S16_LE,
            .ch_info = { .channels = 2, .ch_map = { PAL_CHMAP_CHANNEL_FL, PAL_CHMAP_CHANNEL_FR } },
        },
    };
}

static int apply_volume(pal_stream_handle_t *stream, float volume)
{
    union {
        struct pal_volume_data data;
        struct {
            uint32_t count;
            struct pal_channel_vol_kv pair;
        } one;
    } data = { .one = { .count = 1, .pair = { .channel_mask = 1, .vol = volume } } };

    _Static_assert(offsetof(struct pal_volume_data, volume_pair) == offsetof(__typeof__(data.one), pair),
                   "PAL volume flexible-array layout");
    return pal_stream_set_volume(stream, &data.data);
}

void marble_voice_close(struct marble_voice *voice)
{
    if (!voice->stream)
        return;

    int stop = pal_stream_stop(voice->stream);
    int close = pal_stream_close(voice->stream);
    voice->stream = NULL;
    if (stop || close)
        pa_log_warn("Marble voice: PAL stop %d, close %d", stop, close);
}

static int start_voice(struct marble_voice *voice, int slot, enum marble_voice_route route, float volume)
{
    struct pal_device devices[2];
    pal_stream_handle_t *stream = NULL;
    int error = acquire_pal();
    if (error)
        return error;
    fill_pair(devices, route);
    struct pal_stream_attributes attrs = {
        .type = PAL_STREAM_VOICE_CALL,
        .direction = PAL_AUDIO_INPUT_OUTPUT,
        .info.voice_call_info = { .VSID = slot ? VOICEMMODE2 : VOICEMMODE1, .tty_mode = PAL_TTY_OFF },
        .in_media_config = devices[0].config,
        .out_media_config = devices[1].config,
    };
    error = pal_stream_open(&attrs, 2, devices, 0, NULL, NULL, 0, &stream);
    if (error || !stream)
        return error ? error : -EIO;

    /* Native SessionAlsaVoice reads the cached voice gain during graph start. */
    error = apply_volume(stream, volume);
    if (error)
        pa_log_warn("Marble voice: PAL pre-start gain failed (%d)", error);
    error = pal_stream_start(stream);
    if (error) {
        int close = pal_stream_close(stream);
        if (close)
            pa_log_warn("Marble voice: PAL close after failed start (%d)", close);
        return error;
    }
    *voice = (struct marble_voice) { .stream = stream, .slot = slot, .route = route };
    return 0;
}

void marble_voice_update(struct marble_voice *voice, int slot, enum marble_voice_route route,
                         bool muted, float volume)
{
    int error;
    bool refresh_controls = false;

    if (voice->stream && voice->slot != slot)
        marble_voice_close(voice);
    if (slot < 0)
        return;
    if (!voice->stream) {
        error = start_voice(voice, slot, route, volume);
        if (error) {
            pa_log_warn("Marble voice: PAL start/open for slot %d failed (%d)", slot, error);
            return;
        }
        refresh_controls = true;
    }
    if (voice->route != route) {
        struct pal_device devices[2];
        fill_pair(devices, route);
        error = pal_stream_set_device(voice->stream, 2, devices);
        if (error) {
            pa_log_warn("Marble voice: PAL device update failed (%d)", error);
        } else {
            voice->route = route;
            refresh_controls = true;
        }
    }
    if (refresh_controls || voice->muted != muted) {
        error = pal_stream_set_mute(voice->stream, muted);
        if (error) {
            pa_log_warn("Marble voice: PAL mute update failed (%d)", error);
            if (muted) {
                marble_voice_close(voice);
                return;
            }
            voice->muted = true;
        } else {
            voice->muted = muted;
        }
    }
    if (refresh_controls || !voice->volume_set || voice->volume != volume) {
        error = apply_volume(voice->stream, volume);
        if (error) {
            pa_log_warn("Marble voice: PAL gain update failed (%d)", error);
            voice->volume_set = false;
        } else {
            voice->volume_set = true;
            voice->volume = volume;
        }
    }
}
