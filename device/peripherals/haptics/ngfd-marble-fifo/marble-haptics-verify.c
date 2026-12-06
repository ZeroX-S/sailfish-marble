/* SPDX-License-Identifier: LGPL-2.1-or-later */
#include <gio/gio.h>
#include <stdio.h>
#include <string.h>
#include <signal.h>

#include "hap520.h"

#define BUS "com.nokia.NonGraphicFeedback1.Backend"
#define PATH "/com/nokia/NonGraphicFeedback1"
#define INTERFACE "com.nokia.NonGraphicFeedback1"

static volatile sig_atomic_t interrupted;

static void on_signal(int signo)
{
    interrupted = signo;
}

static void wait_until(gint64 until)
{
    while (!interrupted) {
        gint64 remaining = until - g_get_monotonic_time();
        if (remaining <= 0)
            break;
        g_usleep(MIN(remaining, 10000));
    }
}

static int direct(void)
{
    static const enum haptics_feedback cases[] = {
        CLICK, DOUBLE_CLICK, NOTIFICATION, VIBRATION_300
    };
    static const char *names[] = { "click", "double-click", "notification", "300ms" };
    struct haptics_device device;
    if (haptics_open(&device, true) < 0) {
        perror("open HAP520");
        return 1;
    }

    int result = 1;
    if (haptics_reserve(&device) < 0) {
        perror("reserve HAP520");
        goto done;
    }
    /* Preserve the longest preceding ngfd cooldown before the first pulse. */
    wait_until(g_get_monotonic_time() + 300000);
    for (size_t i = 0; i < G_N_ELEMENTS(cases) && !interrupted; ++i) {
        const struct haptics_pattern *pattern = &haptics_patterns[cases[i]];
        printf("direct begin %s\n", names[i]);
        for (unsigned int pulse = 0; pulse < pattern->count && !interrupted; ++pulse) {
            if (haptics_start(&device, pattern->length_ms, pattern->magnitude) < 0) {
                perror("HAP520 EVIOCSFF/EV_FF");
                goto done;
            }
            gint64 start = g_get_monotonic_time();
            wait_until(start + (pattern->length_ms + 3) * 1000);
            if (haptics_stop(&device) < 0) {
                perror("HAP520 stop/EVIOCRMFF");
                goto done;
            }
            if (pulse + 1 < pattern->count)
                wait_until(start + pattern->interval_ms * 1000);
        }
        if (!interrupted)
            printf("direct accepted %s\n", names[i]);
        wait_until(g_get_monotonic_time() + 350000);
    }
    result = interrupted != 0;

done:
    haptics_close(&device);
    return result;
}

static guint call(GDBusConnection *bus, const char *method, GVariant *args)
{
    GError *error = NULL;
    GVariant *reply = g_dbus_connection_call_sync(
        bus, BUS, PATH, INTERFACE, method, args, G_VARIANT_TYPE("(u)"),
        G_DBUS_CALL_FLAGS_NONE, 2500, NULL, &error);
    guint id = 0;
    if (reply) {
        g_variant_get(reply, "(u)", &id);
        g_variant_unref(reply);
    } else {
        fprintf(stderr, "%s: %s\n", method, error->message);
        g_error_free(error);
    }
    return id;
}

struct status {
    guint id, code;
    gboolean done;
};

static void status_cb(GDBusConnection *bus, const gchar *sender, const gchar *path,
                      const gchar *interface, const gchar *signal, GVariant *args,
                      gpointer user_data)
{
    (void)bus;
    (void)sender;
    (void)path;
    (void)interface;
    (void)signal;
    struct status *status = user_data;
    guint id, code;
    g_variant_get(args, "(uu)", &id, &code);
    if (id == status->id && code <= 1) {
        status->code = code;
        status->done = TRUE;
    }
}

static guint request(GDBusConnection *bus, const char *event)
{
    GVariantBuilder props;
    g_variant_builder_init(&props, G_VARIANT_TYPE("a{sv}"));
    g_variant_builder_add(&props, "{sv}", "media.audio", g_variant_new_boolean(FALSE));
    g_variant_builder_add(&props, "{sv}", "media.leds", g_variant_new_boolean(FALSE));
    return call(bus, "Play", g_variant_new("(sa{sv})", event, &props));
}

static int dbus(const char *single, guint stop_ms, guint stress)
{
    static const char *events[] = {
        "touch", "keyboard", "marble_haptics_double_click", "sms",
        "notification", "marble_haptics_300ms", "ringtone"
    };
    GError *error = NULL;
    GDBusConnection *bus = g_bus_get_sync(G_BUS_TYPE_SYSTEM, NULL, &error);
    if (!bus) {
        fprintf(stderr, "system bus: %s\n", error->message);
        g_error_free(error);
        return 1;
    }

    struct status status = {0};
    guint subscription = g_dbus_connection_signal_subscribe(
        bus, BUS, INTERFACE, "Status", PATH, NULL, G_DBUS_SIGNAL_FLAGS_NONE,
        status_cb, &status, NULL);
    int result = 0;
    if (stress) {
        /* Keep the same unique sender throughout. Avoid ngfd's per-client cap. */
        for (guint i = 0; i < stress && !interrupted; ++i) {
            guint id = request(bus, "touch");
            if (!id || (i % 2 == 0 && call(bus, "Stop", g_variant_new("(u)", id)) != id)) {
                result = 1;
                break;
            }
            while (g_main_context_iteration(NULL, FALSE))
                ;
            g_usleep(5000);
        }
        printf("ngfd stress sent=%u\n", stress);
        wait_until(g_get_monotonic_time() + 250000);
    } else for (size_t i = 0; i < (single ? 1 : G_N_ELEMENTS(events)) && !interrupted; ++i) {
        const char *event = single ? single : events[i];
        guint cancel_ms = single ? stop_ms : (!strcmp(event, "ringtone") ? 325 : 0);
        printf("ngfd begin %s\n", event);
        status = (struct status){ .id = request(bus, event) };
        if (!status.id) {
            result = 1;
            break;
        }
        gint64 start = g_get_monotonic_time();
        gint64 deadline = start + (cancel_ms ? cancel_ms : 2000) * 1000;
        while (!status.done && !interrupted && g_get_monotonic_time() < deadline) {
            while (g_main_context_iteration(NULL, FALSE))
                ;
            g_usleep(4000);
        }
        if (!status.done && (cancel_ms || interrupted)) {
            if (call(bus, "Stop", g_variant_new("(u)", status.id)) != status.id)
                result = 1;
            else
                printf("ngfd stop accepted %s id=%u\n", event, status.id);
        } else if (!status.done || !status.code || cancel_ms) {
            fprintf(stderr, "ngfd unexpected status for %s id=%u done=%d status=%u\n",
                    event, status.id, status.done, status.code);
            result = 1;
        } else {
            printf("ngfd completed %s id=%u\n", event, status.id);
        }
        if (result)
            break;
        wait_until(g_get_monotonic_time() + 350000);
    }

    g_dbus_connection_signal_unsubscribe(bus, subscription);
    g_object_unref(bus);
    return result || interrupted != 0;
}

int main(int argc, char **argv)
{
    setvbuf(stdout, NULL, _IOLBF, 0);
    signal(SIGINT, on_signal);
    signal(SIGTERM, on_signal);

    if (argc == 1)
        return direct() || dbus(NULL, 0, 0);
    if (argc == 2 && !strcmp(argv[1], "--direct"))
        return direct();
    if (argc >= 2 && argc <= 4 && !strcmp(argv[1], "--ngfd")) {
        char *end = NULL;
        guint64 ms = argc == 4 ? g_ascii_strtoull(argv[3], &end, 10) : 0;
        if (argc < 4 || (end != argv[3] && !*end && ms > 0 && ms <= 5000))
            return dbus(argc >= 3 ? argv[2] : NULL, ms, 0);
    }
    if (argc == 2 && !strcmp(argv[1], "--stress"))
        return dbus(NULL, 0, 120);
    fprintf(stderr, "usage: %s [--direct | --ngfd [EVENT [STOP_MS]] | --stress]\n", argv[0]);
    return 2;
}
