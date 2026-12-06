/* SPDX-License-Identifier: LGPL-2.1-or-later */
#include <ngf/haptic.h>
#include <ngf/plugin.h>
#include <string.h>
#include <errno.h>

#include "hap520.h"

#define REQUEST_KEY "plugin.ffmemless.marble"
#define LOG "ffmemless (marble): "

N_PLUGIN_NAME("ffmemless")
N_PLUGIN_DESCRIPTION("Marble HAP520 FIFO and generic evdev force feedback")
N_PLUGIN_VERSION("1.0")

struct playback {
    NSinkInterface *iface;
    NRequest *request;
    const struct haptics_pattern *pattern;
    guint source, pulses;
    gint64 deadline, next_pulse;
    gboolean repeat;
};

static struct haptics_device device = { .fd = -1, .slot = -1 };
static struct playback *active;
static gint64 next_allowed;
static NContext *context;

static enum haptics_feedback feedback_for(NRequest *request)
{
    static const struct {
        const char *effect;
        enum haptics_feedback feedback;
    } effects[] = {
        {"touch_weak", WEAK_CLICK}, {"release_weak", WEAK_CLICK},
        {"release", WEAK_CLICK}, {"drag_end", WEAK_CLICK},
        {"touch_strong", STRONG_CLICK}, {"release_strong", STRONG_CLICK},
        {"strong", STRONG_CLICK}, {"attention", NOTIFICATION},
        {"drag_fail", DOUBLE_CLICK}, {"double_click", DOUBLE_CLICK},
        {"message", NOTIFICATION}, {"notice", NOTIFICATION},
        {"notification", NOTIFICATION}, {"long", VIBRATION_300},
        {"marble_300ms", VIBRATION_300}, {"alarm", RHYTHM},
        {"ringtone", RHYTHM}, {"incoming_call", RHYTHM},
    };
    const char *effect = n_haptic_effect_for_request(request);
    const char *event = n_request_get_name(request);

    if (!g_strcmp0(event, "sms") || !g_strcmp0(event, "sms_fg") ||
        !g_strcmp0(event, "chat") || !g_strcmp0(event, "chat_fg") ||
        !g_strcmp0(event, "email") || !g_strcmp0(event, "calendar"))
        return NOTIFICATION;
    for (size_t i = 0; i < G_N_ELEMENTS(effects); ++i)
        if (!g_strcmp0(effect, effects[i].effect))
            return effects[i].feedback;
    return CLICK;
}

static int cancel(struct playback *playback)
{
    if (playback->source) {
        g_source_remove(playback->source);
        playback->source = 0;
    }
    if (active != playback)
        return 0;
    active = NULL;
    if (haptics_stop(&device) < 0) {
        N_WARNING(LOG "stop/erase: %s", g_strerror(errno));
        return -1;
    }
    return 0;
}

static gboolean step(gpointer data);

static void schedule(struct playback *playback, gint64 when)
{
    gint64 remaining = when - g_get_monotonic_time();
    guint delay = remaining > 0 ? (remaining + 999) / 1000 : 1;
    playback->source = g_timeout_add(delay, step, playback);
}

static gboolean step(gpointer data)
{
    struct playback *playback = data;
    const struct haptics_pattern *pattern = playback->pattern;

    playback->source = 0;
    if (active != playback)
        goto complete;

    if (haptics_stop(&device) < 0)
        goto fail;

    gint64 now = g_get_monotonic_time();
    if (!n_haptic_can_handle(playback->iface, playback->request) ||
        now >= playback->deadline ||
        (!playback->repeat && playback->pulses == pattern->count))
        goto complete;

    gint64 start = MAX(playback->next_pulse, next_allowed);
    if (start > now) {
        schedule(playback, MIN(start, playback->deadline));
        return G_SOURCE_REMOVE;
    }

    guint length = MIN((gint64)pattern->length_ms, (playback->deadline - now) / 1000);
    if (length < 8)
        goto complete;
    if (device.fd < 0 && haptics_open(&device, false) < 0)
        goto fail;
    if (haptics_start(&device, length, pattern->magnitude) < 0) {
        if (errno != ENODEV && errno != ENXIO)
            goto fail;
        haptics_close(&device);
        if (haptics_open(&device, false) < 0 ||
            haptics_start(&device, length, pattern->magnitude) < 0)
            goto fail;
    }

    ++playback->pulses;
    now = g_get_monotonic_time();
    playback->next_pulse = now + pattern->interval_ms * 1000;
    /* Keep the reserved cooldown after cancellation or priority preemption. */
    next_allowed = now + MAX(length * 2, pattern->priority == 2 ?
                      pattern->interval_ms : 0) * 1000;
    schedule(playback, now + (length + 3) * 1000);
    return G_SOURCE_REMOVE;

complete:
    cancel(playback);
    n_sink_interface_complete(playback->iface, playback->request);
    return G_SOURCE_REMOVE;

fail:
    N_WARNING(LOG "evdev playback: %s", g_strerror(errno));
    cancel(playback);
    n_sink_interface_fail(playback->iface, playback->request);
    return G_SOURCE_REMOVE;
}

static int initialize(NSinkInterface *iface)
{
    (void)iface;
    /* A late input node can be opened on the first eligible request. */
    return TRUE;
}

static void shutdown(NSinkInterface *iface)
{
    (void)iface;
    if (active)
        cancel(active);
    haptics_close(&device);
}

static int prepare(NSinkInterface *iface, NRequest *request)
{
    const NProplist *properties = n_request_get_properties(request);
    enum haptics_feedback feedback = feedback_for(request);
    struct playback *playback = g_new0(struct playback, 1);
    playback->iface = iface;
    playback->request = request;
    playback->pattern = &haptics_patterns[feedback];

    guint duration = n_proplist_get_uint(properties, "haptic.duration");
    playback->repeat = feedback == RHYTHM &&
        (n_proplist_get_bool(properties, "sound.repeat") || duration);
    n_request_store_data(request, REQUEST_KEY, playback);
    n_sink_interface_synchronize(iface, request);
    return TRUE;
}

static int play(NSinkInterface *iface, NRequest *request)
{
    (void)iface;
    struct playback *playback = n_request_get_data(request, REQUEST_KEY);
    if (active && active->pattern->priority >= playback->pattern->priority) {
        /* Coalesce bursts and keep a ringing request audible over touch input. */
        schedule(playback, 0);
        return TRUE;
    }
    if (active) {
        struct playback *previous = active;
        cancel(previous);
        n_sink_interface_complete(previous->iface, previous->request);
    }
    active = playback;
    playback->pulses = 0;
    playback->next_pulse = 0;
    guint duration = n_proplist_get_uint(n_request_get_properties(request), "haptic.duration");
    /* Client disconnect also cancels the request. Bound a stale live client. */
    playback->deadline = g_get_monotonic_time() + (gint64)(duration ?
        MIN(duration, 60000U) : 60000) * 1000;
    schedule(playback, next_allowed);
    return TRUE;
}

static int pause_playback(NSinkInterface *iface, NRequest *request)
{
    (void)iface;
    struct playback *playback = n_request_get_data(request, REQUEST_KEY);
    return !playback || cancel(playback) == 0;
}

static void stop(NSinkInterface *iface, NRequest *request)
{
    (void)iface;
    struct playback *playback = n_request_get_data(request, REQUEST_KEY);
    if (playback) {
        n_request_store_data(request, REQUEST_KEY, NULL);
        cancel(playback);
        g_free(playback);
    }
}

static void state_changed(NContext *ctx, const char *key,
                          const NValue *before, const NValue *after, void *data)
{
    (void)ctx;
    (void)key;
    (void)before;
    (void)data;
    if (active && !g_strcmp0(n_value_get_string(after), "active")) {
        struct playback *playback = active;
        cancel(playback);
        n_sink_interface_complete(playback->iface, playback->request);
    }
}

N_PLUGIN_LOAD(plugin)
{
    static const NSinkInterfaceDecl sink = {
        .name = "ffmemless",
        .type = N_SINK_INTERFACE_TYPE_VIBRATOR,
        .initialize = initialize,
        .shutdown = shutdown,
        .can_handle = n_haptic_can_handle,
        .prepare = prepare,
        .play = play,
        .pause = pause_playback,
        .stop = stop,
    };

    context = n_core_get_context(n_plugin_get_core(plugin));
    n_context_subscribe_value_change(context, "call_state.mode", state_changed, NULL);
    n_plugin_register_sink(plugin, &sink);
    return TRUE;
}

N_PLUGIN_UNLOAD(plugin)
{
    (void)plugin;
    n_context_unsubscribe_value_change(context, "call_state.mode", state_changed);
}
