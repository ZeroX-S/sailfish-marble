#include <string.h>

#include <dbus/dbus.h>
#include <pulse/rtclock.h>
#include <pulse/timeval.h>
#include <pulse/xmalloc.h>
#include <pulsecore/core-rtclock.h>
#include <pulsecore/dbus-util.h>
#include <pulsecore/log.h>
#include <pulsecore/module.h>
#include <meego/proplist-nemo.h>
#include <meego/shared-data.h>
#include <meego/volume-proxy.h>

#include "pal-voice.h"
#include "marble-jack.h"

PA_MODULE_AUTHOR("Marble Sailfish port");
PA_MODULE_DESCRIPTION("Marble native PAL cellular voice audio");
PA_MODULE_VERSION("17.0");
PA_MODULE_LOAD_ONCE(true);

#define OFONO "org.ofono"
#define CALL_MANAGER OFONO ".VoiceCallManager"
#define VOICE_CALL OFONO ".VoiceCall"
#define CALL_VOLUME OFONO ".CallVolume"
#define UI_SERVICE "org.nemomobile.voicecall"
#define UI_MANAGER UI_SERVICE ".VoiceCallManager"
#define DBUS_PROPS "org.freedesktop.DBus.Properties"
#define PHONE_ROLE "sink-input-by-media-role:phone"
#define CALL_LEVEL_DEFAULT (PA_VOLUME_NORM * 5 / 9)

enum request_kind { CALLS_0, CALLS_1, VOLUME_0, VOLUME_1, UI, REQUEST_COUNT };
static const char *const modem_paths[] = { "/ril_0", "/ril_1" };

struct data;
struct request {
    struct data *owner;
    enum request_kind kind;
    DBusPendingCall *pending;
    bool again;
};

struct data {
    pa_core *core;
    pa_dbus_wrap_connection *system_bus;
    pa_dbus_wrap_connection *session_bus;
    pa_time_event *timer;
    pa_shared_data *shared;
    pa_volume_proxy *proxy;
    pa_hook_slot *volume_hook;
    struct request requests[REQUEST_COUNT];
    struct marble_voice voice;
    struct marble_jack *jack;
    enum marble_jack_state jack_state;
    bool armed[2], active[2], modem_mute[2], ui_mute, speaker, in_call;
    float level;
    char *previous_call_state;
};

static void reconcile(struct data *d)
{
    int slot = d->voice.stream ? d->voice.slot : -1;
    if (slot < 0 || !d->active[slot] || !d->armed[slot])
        slot = d->active[0] && d->armed[0] ? 0 : d->active[1] && d->armed[1] ? 1 : -1;

    if ((slot >= 0) != d->in_call) {
        d->in_call = slot >= 0;
        if (d->in_call) {
            pa_cvolume vol;
            d->previous_call_state = pa_xstrdup(pa_shared_data_gets(d->shared, PA_NEMO_PROP_CALL_STATE));
            if (!pa_volume_proxy_get_volume(d->proxy, PHONE_ROLE, &vol)) {
                pa_cvolume_set(&vol, 1, CALL_LEVEL_DEFAULT);
                pa_volume_proxy_set_volume(d->proxy, PHONE_ROLE, &vol, true);
            }
            d->level = (float) PA_MIN(pa_cvolume_avg(&vol), PA_VOLUME_NORM) / PA_VOLUME_NORM;
            pa_shared_data_sets(d->shared, PA_NEMO_PROP_CALL_STATE, PA_NEMO_PROP_CALL_STATE_ACTIVE);
        } else {
            const char *state = pa_shared_data_gets(d->shared, PA_NEMO_PROP_CALL_STATE);
            if (state && !strcmp(state, PA_NEMO_PROP_CALL_STATE_ACTIVE))
                pa_shared_data_sets(d->shared, PA_NEMO_PROP_CALL_STATE,
                                    d->previous_call_state ? d->previous_call_state : PA_NEMO_PROP_CALL_STATE_INACTIVE);
            pa_xfree(d->previous_call_state);
            d->previous_call_state = NULL;
        }
    }
    enum marble_voice_route route = d->speaker ? MARBLE_VOICE_SPEAKERPHONE : MARBLE_VOICE_EARPIECE;
    if (d->jack_state == MARBLE_JACK_HEADPHONE)
        route = MARBLE_VOICE_WIRED_HEADPHONE;
    else if (d->jack_state == MARBLE_JACK_HEADSET)
        route = MARBLE_VOICE_WIRED_HEADSET;
    marble_voice_update(&d->voice, slot, route,
                        slot >= 0 && (d->modem_mute[slot] || d->ui_mute), d->level);
}

static void jack_changed(void *userdata, enum marble_jack_state state)
{
    struct data *d = userdata;
    d->jack_state = state;
    if (d->in_call)
        reconcile(d);
}

static pa_hook_result_t phone_volume_changed(void *proxy, void *entry, void *userdata)
{
    (void) proxy;
    struct data *d = userdata;
    const pa_volume_proxy_entry *volume = entry;
    if (!strcmp(volume->name, PHONE_ROLE)) {
        d->level = (float) PA_MIN(pa_cvolume_avg(&volume->volume), PA_VOLUME_NORM) / PA_VOLUME_NORM;
        if (d->in_call)
            reconcile(d);
    }
    return PA_HOOK_OK;
}

static bool lookup(DBusMessageIter dict, const char *key, int type, void *result)
{
    DBusMessageIter item;
    dbus_message_iter_recurse(&dict, &item);
    for (; dbus_message_iter_get_arg_type(&item) == DBUS_TYPE_DICT_ENTRY; dbus_message_iter_next(&item)) {
        DBusMessageIter entry, value;
        const char *name;
        dbus_message_iter_recurse(&item, &entry);
        dbus_message_iter_get_basic(&entry, &name);
        if (strcmp(name, key))
            continue;
        dbus_message_iter_next(&entry);
        dbus_message_iter_recurse(&entry, &value);
        if (dbus_message_iter_get_arg_type(&value) != type)
            return false;
        dbus_message_iter_get_basic(&value, result);
        return true;
    }
    return false;
}

static bool any_active(DBusMessageIter array)
{
    DBusMessageIter item;
    dbus_message_iter_recurse(&array, &item);
    for (; dbus_message_iter_get_arg_type(&item) == DBUS_TYPE_STRUCT; dbus_message_iter_next(&item)) {
        DBusMessageIter call;
        const char *state;
        dbus_message_iter_recurse(&item, &call);
        dbus_message_iter_next(&call);
        if (lookup(call, "State", DBUS_TYPE_STRING, &state) && !strcmp(state, "active"))
            return true;
    }
    return false;
}

static void query(struct data *d, enum request_kind kind);

static void answer(DBusPendingCall *pending, void *userdata)
{
    struct request *request = userdata;
    struct data *d = request->owner;
    enum request_kind kind = request->kind;
    bool again = request->again;
    DBusMessage *msg = dbus_pending_call_steal_reply(pending);
    DBusMessageIter args;
    const bool ok = msg && dbus_message_get_type(msg) == DBUS_MESSAGE_TYPE_METHOD_RETURN;

    request->pending = NULL;
    request->again = false;
    dbus_pending_call_unref(pending);
    if (kind < VOLUME_0) {
        d->active[kind] = ok && dbus_message_has_signature(msg, "a(oa{sv})") &&
                          dbus_message_iter_init(msg, &args) && any_active(args);
    } else if (kind < UI) {
        const int slot = kind - VOLUME_0;
        dbus_bool_t muted;
        if (ok && dbus_message_has_signature(msg, "a{sv}") && dbus_message_iter_init(msg, &args) &&
            lookup(args, "Muted", DBUS_TYPE_BOOLEAN, &muted)) {
            d->modem_mute[slot] = muted;
            d->armed[slot] = true;
        }
    } else if (ok && dbus_message_has_signature(msg, "a{sv}") && dbus_message_iter_init(msg, &args)) {
        const char *mode;
        dbus_bool_t muted;
        if (lookup(args, "audioMode", DBUS_TYPE_STRING, &mode))
            d->speaker = !strcmp(mode, "ihf") || !strcmp(mode, "speaker");
        if (lookup(args, "isMicrophoneMuted", DBUS_TYPE_BOOLEAN, &muted))
            d->ui_mute = muted;
    }

    if (msg)
        dbus_message_unref(msg);
    if (again)
        query(d, kind);
    reconcile(d);
}

static void query(struct data *d, enum request_kind kind)
{
    struct request *request = &d->requests[kind];
    pa_dbus_wrap_connection *bus = kind == UI ? d->session_bus : d->system_bus;
    DBusMessage *msg;

    if (!bus)
        return;
    if (request->pending) {
        request->again = true;
        return;
    }
    if (kind == UI) {
        const char *iface = UI_MANAGER;
        msg = dbus_message_new_method_call(UI_SERVICE, "/", DBUS_PROPS, "GetAll");
        if (msg && !dbus_message_append_args(msg, DBUS_TYPE_STRING, &iface, DBUS_TYPE_INVALID)) {
            dbus_message_unref(msg);
            return;
        }
    } else if (kind < VOLUME_0) {
        msg = dbus_message_new_method_call(OFONO, modem_paths[kind], CALL_MANAGER, "GetCalls");
    } else {
        msg = dbus_message_new_method_call(OFONO, modem_paths[kind - VOLUME_0], CALL_VOLUME, "GetProperties");
    }
    if (!msg)
        return;
    DBusConnection *connection = pa_dbus_wrap_connection_get(bus);
    dbus_connection_send_with_reply(connection, msg, &request->pending, 1200);
    dbus_message_unref(msg);
    if (request->pending && !dbus_pending_call_set_notify(request->pending, answer, request, NULL)) {
        dbus_pending_call_cancel(request->pending);
        dbus_pending_call_unref(request->pending);
        request->pending = NULL;
    }
}

static void cancel(struct data *d, enum request_kind first, enum request_kind end)
{
    for (enum request_kind i = first; i < end; i++) {
        struct request *r = &d->requests[i];
        if (r->pending) {
            dbus_pending_call_cancel(r->pending);
            dbus_pending_call_unref(r->pending);
            r->pending = NULL;
        }
        r->again = false;
    }
}

static void reset_system(struct data *d)
{
    cancel(d, CALLS_0, UI);
    memset(d->active, 0, sizeof(d->active));
    memset(d->armed, 0, sizeof(d->armed));
    memset(d->modem_mute, 0, sizeof(d->modem_mute));
    d->speaker = false;
    reconcile(d);
}

static int path_slot(const char *path)
{
    if (!path)
        return -1;
    for (size_t i = 0; i < PA_ELEMENTSOF(modem_paths); i++) {
        size_t len = strlen(modem_paths[i]);
        if (!strncmp(path, modem_paths[i], len) && (!path[len] || path[len] == '/'))
            return (int) i;
    }
    return -1;
}

static DBusHandlerResult filter(DBusConnection *bus, DBusMessage *msg, void *userdata)
{
    struct data *d = userdata;
    bool system = d->system_bus && bus == pa_dbus_wrap_connection_get(d->system_bus);
    if (dbus_message_is_signal(msg, DBUS_INTERFACE_DBUS, "NameOwnerChanged") &&
        dbus_message_has_sender(msg, DBUS_SERVICE_DBUS)) {
        const char *name;
        const char *old_owner;
        const char *new_owner;
        if (!dbus_message_get_args(msg, NULL, DBUS_TYPE_STRING, &name,
                                   DBUS_TYPE_STRING, &old_owner, DBUS_TYPE_STRING, &new_owner,
                                   DBUS_TYPE_INVALID) || strcmp(name, system ? OFONO : UI_SERVICE))
            return DBUS_HANDLER_RESULT_NOT_YET_HANDLED;
        if (system) {
            reset_system(d);
            for (enum request_kind i = CALLS_0; i < UI; i++)
                query(d, i);
        } else {
            cancel(d, UI, REQUEST_COUNT);
            query(d, UI);
        }
    } else if (system) {
        const int slot = path_slot(dbus_message_get_path(msg));
        if (slot >= 0 && (dbus_message_is_signal(msg, CALL_MANAGER, "CallAdded") ||
                          dbus_message_is_signal(msg, CALL_MANAGER, "CallRemoved"))) {
            query(d, CALLS_0 + slot);
            query(d, VOLUME_0 + slot);
        } else if (slot >= 0 && dbus_message_is_signal(msg, VOICE_CALL, "PropertyChanged")) {
            query(d, CALLS_0 + slot);
            if (!d->armed[slot])
                query(d, VOLUME_0 + slot);
        } else if (slot >= 0 && dbus_message_is_signal(msg, CALL_VOLUME, "PropertyChanged")) {
            query(d, VOLUME_0 + slot);
        }
    } else if (dbus_message_is_signal(msg, UI_MANAGER, "audioModeChanged") ||
               dbus_message_is_signal(msg, UI_MANAGER, "microphoneMutedChanged") ||
               dbus_message_is_signal(msg, DBUS_PROPS, "PropertiesChanged")) {
        query(d, UI);
    }
    return DBUS_HANDLER_RESULT_NOT_YET_HANDLED;
}

static pa_dbus_wrap_connection *connect_bus(struct data *d, DBusBusType type)
{
    DBusError error = DBUS_ERROR_INIT;
    pa_dbus_wrap_connection *wrap = pa_dbus_wrap_connection_new(d->core->mainloop, true, type, &error);
    if (wrap) {
        DBusConnection *bus = pa_dbus_wrap_connection_get(wrap);
        int matches = type == DBUS_BUS_SYSTEM ?
            pa_dbus_add_matches(bus, &error,
                "type='signal',sender='" OFONO "',interface='" CALL_MANAGER "'",
                "type='signal',sender='" OFONO "',interface='" VOICE_CALL "',member='PropertyChanged'",
                "type='signal',sender='" OFONO "',interface='" CALL_VOLUME "',member='PropertyChanged'",
                "type='signal',sender='org.freedesktop.DBus',member='NameOwnerChanged',arg0='" OFONO "'", NULL) :
            pa_dbus_add_matches(bus, &error,
                "type='signal',sender='" UI_SERVICE "',path='/',interface='" UI_MANAGER "'",
                "type='signal',sender='" UI_SERVICE "',path='/',interface='" DBUS_PROPS "'",
                "type='signal',sender='org.freedesktop.DBus',member='NameOwnerChanged',arg0='" UI_SERVICE "'", NULL);
        if (matches >= 0 && dbus_connection_add_filter(bus, filter, d, NULL))
            return wrap;
        pa_dbus_wrap_connection_free(wrap);
    }
    pa_log_debug("Marble voice: D-Bus connection unavailable (%s)", error.message ? error.message : "no filter");
    dbus_error_free(&error);
    return NULL;
}

static bool connected(pa_dbus_wrap_connection *bus)
{
    return bus && dbus_connection_get_is_connected(pa_dbus_wrap_connection_get(bus));
}

static void poll_buses(pa_mainloop_api *api, pa_time_event *ev, const struct timeval *tv, void *userdata)
{
    (void) api;
    (void) tv;
    struct data *d = userdata;
    if (!connected(d->system_bus)) {
        reset_system(d);
        if (d->system_bus)
            pa_dbus_wrap_connection_free(d->system_bus);
        d->system_bus = connect_bus(d, DBUS_BUS_SYSTEM);
    }
    if (!connected(d->session_bus)) {
        cancel(d, UI, REQUEST_COUNT);
        if (d->session_bus)
            pa_dbus_wrap_connection_free(d->session_bus);
        d->session_bus = connect_bus(d, DBUS_BUS_SESSION);
    }
    /* Recover if a service attaches after PulseAudio or a signal arrived before
     * its exported object. All requests are bounded and asynchronous. */
    for (enum request_kind i = CALLS_0; i < REQUEST_COUNT; i++)
        query(d, i);
    pa_core_rttime_restart(d->core, ev, pa_rtclock_now() + 2 * PA_USEC_PER_SEC);
}

int pa__init(pa_module *module)
{
    struct data *d = pa_xnew0(struct data, 1);
    module->userdata = d;
    d->core = module->core;
    d->shared = pa_shared_data_get(d->core);
    d->proxy = pa_volume_proxy_get(d->core);
    d->volume_hook = pa_hook_connect(&pa_volume_proxy_hooks(d->proxy)[PA_VOLUME_PROXY_HOOK_CHANGED],
                                     PA_HOOK_LATE, phone_volume_changed, d);
    for (enum request_kind i = CALLS_0; i < REQUEST_COUNT; i++) {
        d->requests[i].owner = d;
        d->requests[i].kind = i;
    }
    d->jack = marble_jack_new(d->core, jack_changed, d);
    d->timer = pa_core_rttime_new(d->core, pa_rtclock_now(), poll_buses, d);
    return 0;
}

void pa__done(pa_module *module)
{
    struct data *d = module->userdata;
    d->core->mainloop->time_free(d->timer);
    pa_hook_slot_free(d->volume_hook);
    reset_system(d);
    marble_jack_free(d->jack);
    cancel(d, UI, REQUEST_COUNT);
    if (d->system_bus)
        pa_dbus_wrap_connection_free(d->system_bus);
    if (d->session_bus)
        pa_dbus_wrap_connection_free(d->session_bus);
    pa_volume_proxy_unref(d->proxy);
    pa_shared_data_unref(d->shared);
    pa_xfree(d);
}
