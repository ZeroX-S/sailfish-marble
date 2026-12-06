#include <assert.h>
#include <errno.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#include <dbus/dbus.h>

#define OFONO "org.ofono"
#define CALL_MANAGER OFONO ".VoiceCallManager"
#define CALL OFONO ".VoiceCall"
#define VOL OFONO ".CallVolume"
#define UI "org.nemomobile.voicecall"
#define UI_MANAGER UI ".VoiceCallManager"
#define PROPS "org.freedesktop.DBus.Properties"
#define MAINVOL "com.Meego.MainVolume2"
#define MAINVOL_PATH "/com/meego/mainvolume2"

static const char *const modems[] = { "/ril_0", "/ril_1" };
static const char *const calls[] = { "/ril_0/voicecall01", "/ril_1/voicecall01" };
static const char *states[2];
static const char *ui_mode = "earpiece";
static dbus_bool_t ui_muted, ofono_muted[2];
static DBusConnection *system_bus, *session_bus;
static const char *trace;

static void prop(DBusMessageIter *dict, const char *name, int type, const char *sig, const void *value)
{
    DBusMessageIter entry, variant;
    assert(dbus_message_iter_open_container(dict, DBUS_TYPE_DICT_ENTRY, NULL, &entry));
    assert(dbus_message_iter_append_basic(&entry, DBUS_TYPE_STRING, &name));
    assert(dbus_message_iter_open_container(&entry, DBUS_TYPE_VARIANT, sig, &variant));
    assert(dbus_message_iter_append_basic(&variant, type, value));
    assert(dbus_message_iter_close_container(&entry, &variant));
    assert(dbus_message_iter_close_container(dict, &entry));
}

static void send_message(DBusConnection *bus, DBusMessage *msg)
{
    assert(msg && dbus_connection_send(bus, msg, NULL));
    dbus_message_unref(msg);
    dbus_connection_flush(bus);
}

static DBusHandlerResult service(DBusConnection *bus, DBusMessage *msg, void *data)
{
    (void) data;
    const char *path = dbus_message_get_path(msg);
    int slot = path && !strcmp(path, modems[1]);
    const bool is_ui = bus == session_bus && path && !strcmp(path, "/") &&
                       dbus_message_is_method_call(msg, PROPS, "GetAll");
    const bool is_calls = bus == system_bus && path && !strcmp(path, modems[slot]) &&
                          dbus_message_is_method_call(msg, CALL_MANAGER, "GetCalls");
    const bool is_mute = bus == system_bus && path && !strcmp(path, modems[slot]) &&
                         dbus_message_is_method_call(msg, VOL, "GetProperties");
    if (!is_ui && !is_calls && !is_mute)
        return DBUS_HANDLER_RESULT_NOT_YET_HANDLED;

    DBusMessage *reply = dbus_message_new_method_return(msg);
    DBusMessageIter args, dict, array, call;
    assert(reply);
    dbus_message_iter_init_append(reply, &args);
    if (is_calls) {
        assert(dbus_message_iter_open_container(&args, DBUS_TYPE_ARRAY, "(oa{sv})", &array));
        if (states[slot]) {
            assert(dbus_message_iter_open_container(&array, DBUS_TYPE_STRUCT, NULL, &call));
            assert(dbus_message_iter_append_basic(&call, DBUS_TYPE_OBJECT_PATH, &calls[slot]));
            assert(dbus_message_iter_open_container(&call, DBUS_TYPE_ARRAY, "{sv}", &dict));
            prop(&dict, "State", DBUS_TYPE_STRING, "s", &states[slot]);
            assert(dbus_message_iter_close_container(&call, &dict));
            assert(dbus_message_iter_close_container(&array, &call));
        }
        assert(dbus_message_iter_close_container(&args, &array));
    } else {
        assert(dbus_message_iter_open_container(&args, DBUS_TYPE_ARRAY, "{sv}", &dict));
        if (is_ui) {
            prop(&dict, "audioMode", DBUS_TYPE_STRING, "s", &ui_mode);
            prop(&dict, "isMicrophoneMuted", DBUS_TYPE_BOOLEAN, "b", &ui_muted);
        } else {
            prop(&dict, "Muted", DBUS_TYPE_BOOLEAN, "b", &ofono_muted[slot]);
        }
        assert(dbus_message_iter_close_container(&args, &dict));
    }
    send_message(bus, reply);
    return DBUS_HANDLER_RESULT_HANDLED;
}

static void set_property_signal(const char *path, const char *iface, const char *key,
                                int type, const char *sig, const void *value)
{
    DBusMessage *msg = dbus_message_new_signal(path, iface, "PropertyChanged");
    DBusMessageIter args, variant;
    assert(msg);
    dbus_message_iter_init_append(msg, &args);
    assert(dbus_message_iter_append_basic(&args, DBUS_TYPE_STRING, &key));
    assert(dbus_message_iter_open_container(&args, DBUS_TYPE_VARIANT, sig, &variant));
    assert(dbus_message_iter_append_basic(&variant, type, value));
    assert(dbus_message_iter_close_container(&args, &variant));
    send_message(system_bus, msg);
}

static void call_added(int slot, const char *state)
{
    states[slot] = state;
    DBusMessage *msg = dbus_message_new_signal(modems[slot], CALL_MANAGER, "CallAdded");
    DBusMessageIter args, dict;
    assert(msg);
    dbus_message_iter_init_append(msg, &args);
    assert(dbus_message_iter_append_basic(&args, DBUS_TYPE_OBJECT_PATH, &calls[slot]));
    assert(dbus_message_iter_open_container(&args, DBUS_TYPE_ARRAY, "{sv}", &dict));
    prop(&dict, "State", DBUS_TYPE_STRING, "s", &states[slot]);
    assert(dbus_message_iter_close_container(&args, &dict));
    send_message(system_bus, msg);
}

static void call_removed(int slot)
{
    states[slot] = NULL;
    DBusMessage *msg = dbus_message_new_signal(modems[slot], CALL_MANAGER, "CallRemoved");
    assert(msg && dbus_message_append_args(msg, DBUS_TYPE_OBJECT_PATH, &calls[slot], DBUS_TYPE_INVALID));
    send_message(system_bus, msg);
}

static void pump(void)
{
    dbus_connection_read_write_dispatch(system_bus, 0);
    dbus_connection_read_write_dispatch(session_bus, 0);
    struct timespec delay = { .tv_nsec = 20000000 };
    nanosleep(&delay, NULL);
}

static unsigned seen(const char *needle)
{
    FILE *file = fopen(trace, "r");
    char line[256];
    unsigned n = 0;
    if (!file && errno == ENOENT)
        return 0;
    assert(file);
    while (fgets(line, sizeof(line), file))
        n += strstr(line, needle) != NULL;
    fclose(file);
    return n;
}

static void require(const char *needle, unsigned count)
{
    for (unsigned i = 0; i < 300; i++) {
        if (seen(needle) >= count) {
            printf("PASS %s count >= %u\n", needle, count);
            return;
        }
        pump();
    }
    fprintf(stderr, "Missing %s count %u\n", needle, count);
    exit(1);
}

static void pulse_properties(const char *call_state, int set_step)
{
    DBusError error = DBUS_ERROR_INIT;
    DBusConnection *peer;
    const char *iface = MAINVOL;
    const char *property = set_step < 0 ? "CallState" : "CurrentStep";
    assert(setgid(100000) == 0 && setuid(100000) == 0);
    peer = dbus_connection_open_private(getenv("MARBLE_PULSE_PEER"), &error);
    if (!peer)
        fprintf(stderr, "PulseAudio peer: %s\n", error.message);
    assert(peer);
    if (set_step >= 0) {
        const char *count_property = "StepCount";
        DBusMessage *request = dbus_message_new_method_call(NULL, MAINVOL_PATH, PROPS, "Get");
        assert(request && dbus_message_append_args(request, DBUS_TYPE_STRING, &iface,
                                                    DBUS_TYPE_STRING, &count_property, DBUS_TYPE_INVALID));
        DBusMessage *reply = dbus_connection_send_with_reply_and_block(peer, request, 3500, &error);
        DBusMessageIter args, variant;
        dbus_uint32_t count;
        assert(reply && dbus_message_has_signature(reply, "v") && dbus_message_iter_init(reply, &args));
        dbus_message_iter_recurse(&args, &variant);
        assert(dbus_message_iter_get_arg_type(&variant) == DBUS_TYPE_UINT32);
        dbus_message_iter_get_basic(&variant, &count);
        assert(count > 1 && count < 100);
        set_step = (int) count - 1;
        dbus_message_unref(reply);
        dbus_message_unref(request);
    }
    DBusMessage *msg = dbus_message_new_method_call(NULL, MAINVOL_PATH, PROPS, set_step < 0 ? "Get" : "Set");
    assert(msg && dbus_message_append_args(msg, DBUS_TYPE_STRING, &iface,
                                           DBUS_TYPE_STRING, &property, DBUS_TYPE_INVALID));
    if (set_step >= 0) {
        dbus_uint32_t value = (dbus_uint32_t) set_step;
        DBusMessageIter args, variant;
        dbus_message_iter_init_append(msg, &args);
        assert(dbus_message_iter_open_container(&args, DBUS_TYPE_VARIANT, "u", &variant));
        assert(dbus_message_iter_append_basic(&variant, DBUS_TYPE_UINT32, &value));
        assert(dbus_message_iter_close_container(&args, &variant));
    }

    DBusMessage *reply = dbus_connection_send_with_reply_and_block(peer, msg, 3500, &error);
    if (!reply)
        fprintf(stderr, "MainVolume2: %s\n", error.message);
    assert(reply);
    if (set_step < 0) {
        DBusMessageIter args, variant;
        const char *value;
        assert(dbus_message_has_signature(reply, "v") && dbus_message_iter_init(reply, &args));
        dbus_message_iter_recurse(&args, &variant);
        assert(dbus_message_iter_get_arg_type(&variant) == DBUS_TYPE_STRING);
        dbus_message_iter_get_basic(&variant, &value);
        assert(!strcmp(value, call_state));
    }
    dbus_message_unref(reply);
    dbus_message_unref(msg);
    dbus_connection_close(peer);
    dbus_connection_unref(peer);
    _exit(0);
}

static void check_pulse(const char *call_state, int step)
{
    pid_t child = fork();
    int status;
    assert(child >= 0);
    if (!child)
        pulse_properties(call_state, step);
    for (unsigned i = 0; i < 250; i++) {
        pid_t reaped = waitpid(child, &status, WNOHANG);
        assert(reaped >= 0);
        if (reaped) {
            assert(WIFEXITED(status) && WEXITSTATUS(status) == 0);
            if (step >= 0)
                puts("PASS MainVolume2 CurrentStep changed to the highest call step");
            else
                printf("PASS MainVolume2 CallState=%s\n", call_state);
            return;
        }
        pump();
    }
    abort();
}

static void wired_call(void)
{
    require("route=headset_mic", 1);
    call_added(0, "active");
    require("VOICE_OPEN 11C05000 wired_headset", 1);
    require("VOICE_START", 1);
    check_pulse("active", -1);
    check_pulse("active", 0);
    require("VOICE_VOLUME 1.000", 1);

    assert(system("printf '0\\n' > /run/jack-command") == 0);
    require("VOICE_ROUTE handset", 1);
    assert(system("printf '1\\n' > /run/jack-command") == 0);
    require("VOICE_ROUTE wired_headphone", 1);

    ui_muted = true;
    send_message(session_bus, dbus_message_new_signal("/", UI_MANAGER, "microphoneMutedChanged"));
    require("VOICE_MUTE 1", 1);
    ofono_muted[0] = true;
    set_property_signal(modems[0], VOL, "Muted", DBUS_TYPE_BOOLEAN, "b", &ofono_muted[0]);
    ui_muted = false;
    send_message(session_bus, dbus_message_new_signal("/", UI_MANAGER, "microphoneMutedChanged"));
    ofono_muted[0] = false;
    set_property_signal(modems[0], VOL, "Muted", DBUS_TYPE_BOOLEAN, "b", &ofono_muted[0]);
    require("VOICE_MUTE 0", 4);

    ui_mode = "ihf";
    send_message(session_bus, dbus_message_new_signal("/", UI_MANAGER, "audioModeChanged"));
    assert(system("printf '0\\n' > /run/jack-command") == 0);
    require("VOICE_ROUTE speaker", 1);
    assert(system("printf '2\\n' > /run/jack-command") == 0);
    require("VOICE_ROUTE wired_headset", 1);
    assert(seen("VOICE_OPEN") == 1 && seen("VOICE_STOP") == 0);

    call_removed(0);
    require("VOICE_STOP", 1);
    require("VOICE_CLOSE", 1);
    check_pulse("inactive", -1);
    assert(seen("refs=1") == 1 && seen("refs=2") == 1);
    puts("PASS in-call TRRS, earpiece, TRS, speaker fallback and TRRS restoration on one PAL stream");
}

int main(int argc, char **argv)
{
    trace = getenv("MARBLE_PAL_TRACE");
    assert(trace);
    DBusError error = DBUS_ERROR_INIT;
    system_bus = dbus_bus_get_private(DBUS_BUS_SYSTEM, &error);
    assert(system_bus && dbus_bus_request_name(system_bus, OFONO, DBUS_NAME_FLAG_DO_NOT_QUEUE, &error) == DBUS_REQUEST_NAME_REPLY_PRIMARY_OWNER);
    assert(setresuid(100000, 100000, 0) == 0);
    session_bus = dbus_bus_get_private(DBUS_BUS_SESSION, &error);
    assert(session_bus && dbus_bus_request_name(session_bus, UI, DBUS_NAME_FLAG_DO_NOT_QUEUE, &error) == DBUS_REQUEST_NAME_REPLY_PRIMARY_OWNER);
    assert(setresuid(0, 0, 0) == 0);
    assert(dbus_connection_add_filter(system_bus, service, NULL, NULL));
    assert(dbus_connection_add_filter(session_bus, service, NULL, NULL));

    if (argc == 2 && !strcmp(argv[1], "--wired")) {
        wired_call();
        return 0;
    }

    require("MEDIA_WRITE", 1);
    call_added(0, "dialing");
    for (unsigned i = 0; i < 30; i++)
        pump();
    states[0] = "alerting";
    set_property_signal(calls[0], CALL, "State", DBUS_TYPE_STRING, "s", &states[0]);
    for (unsigned i = 0; i < 30; i++)
        pump();
    assert(seen("VOICE_OPEN") == 0);
    puts("PASS dialing and alerting leave the voice stream closed");

    states[0] = "active";
    set_property_signal(calls[0], CALL, "State", DBUS_TYPE_STRING, "s", &states[0]);
    require("VOICE_OPEN 11C05000 handset", 1);
    require("VOICE_START", 1);
    require("VOICE_MUTE 0", 1);
    require("voice=1", 1);
    check_pulse("active", -1);
    check_pulse("active", 0);
    require("VOICE_VOLUME 1.000", 1);

    ui_mode = "ihf";
    send_message(session_bus, dbus_message_new_signal("/", UI_MANAGER, "audioModeChanged"));
    require("VOICE_ROUTE speaker", 1);
    ui_mode = "earpiece";
    send_message(session_bus, dbus_message_new_signal("/", UI_MANAGER, "audioModeChanged"));
    require("VOICE_ROUTE handset", 1);
    require("VOICE_MUTE 0", 3);

    ui_muted = true;
    send_message(session_bus, dbus_message_new_signal("/", UI_MANAGER, "microphoneMutedChanged"));
    require("VOICE_MUTE 1", 1);
    ui_muted = false;
    send_message(session_bus, dbus_message_new_signal("/", UI_MANAGER, "microphoneMutedChanged"));
    require("VOICE_MUTE 0", 4);
    ofono_muted[0] = true;
    set_property_signal(modems[0], VOL, "Muted", DBUS_TYPE_BOOLEAN, "b", &ofono_muted[0]);
    require("VOICE_MUTE 1", 2);
    assert(seen("VOICE_OPEN") == 1 && seen("VOICE_STOP") == 0);

    states[0] = "disconnected";
    set_property_signal(calls[0], CALL, "State", DBUS_TYPE_STRING, "s", &states[0]);
    require("VOICE_STOP", 1);
    require("VOICE_CLOSE", 1);
    check_pulse("inactive", -1);
    call_removed(0);
    require("voice=0", seen("voice=0") + 1);
    puts("PASS the P1 PCM writes after voice teardown");

    call_added(1, "active");
    require("VOICE_OPEN 11DC5000 handset", 1);
    require("VOICE_START", 2);
    call_removed(1);
    require("VOICE_CLOSE", 2);

    ofono_muted[0] = false;
    set_property_signal(modems[0], VOL, "Muted", DBUS_TYPE_BOOLEAN, "b", &ofono_muted[0]);
    call_added(0, "active");
    require("VOICE_START", 3);
    assert(dbus_bus_release_name(system_bus, OFONO, &error) == DBUS_RELEASE_NAME_REPLY_RELEASED);
    require("VOICE_CLOSE", 3);
    check_pulse("inactive", -1);
    assert(seen("refs=1") == 1 && seen("refs=2") == 1);
    puts("PASS PAL initialization shared by media and voice in the same daemon");
    return 0;
}
