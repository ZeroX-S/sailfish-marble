// SPDX-License-Identifier: GPL-2.0-only
#include "wifi-hidl-client.h"
#include <gio/gio.h>
#include <glib-unix.h>
#include <signal.h>
#include <stdio.h>
#include <string.h>

#define TECHNOLOGY "/net/connman/technology/wifi"

typedef struct {
    GMainLoop *loop;
    GDBusConnection *bus;
    MarbleWifiHal *hal;
    gboolean connman_present;
    gboolean desired;
    gboolean actual;
    guint power_timer;
    guint discovery_timer;
    guint power_attempts;
    guint discovery_attempts;
    int result;
} Controller;

static void fail(Controller *self, const char *reason)
{
    g_printerr("marble_wifi_connman_controller=blocked|reason=%s\n", reason);
    self->result = 1;
    g_main_loop_quit(self->loop);
}

static gboolean rfkill_unblocked(void)
{
    const char *phy = "/sys/class/net/wlan0/phy80211";
    GDir *dir = g_dir_open(phy, 0, NULL);
    if (!dir)
        return FALSE;
    const char *name;
    gboolean ready = FALSE;
    guint count = 0;
    while ((name = g_dir_read_name(dir))) {
        if (!g_str_has_prefix(name, "rfkill"))
            continue;
        count++;
        gchar *soft_path = g_build_filename(phy, name, "soft", NULL);
        gchar *hard_path = g_build_filename(phy, name, "hard", NULL);
        gchar *soft = NULL, *hard = NULL;
        ready = g_file_get_contents(soft_path, &soft, NULL, NULL) &&
            g_file_get_contents(hard_path, &hard, NULL, NULL) &&
            !strcmp(soft, "0\n") && !strcmp(hard, "0\n");
        g_free(soft_path);
        g_free(hard_path);
        g_free(soft);
        g_free(hard);
    }
    g_dir_close(dir);
    return count == 1 && ready;
}

/* ConnMan owns the desired state and rfkill. This process only follows that
 * state through the original Android IWifi HAL; it never writes Powered or
 * overrides rfkill. Wait briefly for ConnMan's rfkill transaction to finish. */
static gboolean apply_power(gpointer data)
{
    Controller *self = data;
    if (self->desired && !rfkill_unblocked()) {
        if (++self->power_attempts < 100)
            return G_SOURCE_CONTINUE;
        self->power_timer = 0;
        fail(self, "connman-radio-remained-blocked");
        return G_SOURCE_REMOVE;
    }
    self->power_timer = 0;
    if (!marble_wifi_hal_set_enabled(self->hal, self->desired)) {
        fail(self, self->desired ? "android-hal-enable" : "android-hal-disable");
        return G_SOURCE_REMOVE;
    }
    self->actual = self->desired;
    g_print("marble_wifi_hal_power=applied|source=connman|powered=%s|iface=wlan0\n",
            self->actual ? "true" : "false");
    return G_SOURCE_REMOVE;
}

static void set_desired(Controller *self, gboolean powered)
{
    if (self->desired == powered && self->actual == powered)
        return;
    if (self->power_timer) {
        g_source_remove(self->power_timer);
        self->power_timer = 0;
    }
    self->desired = powered;
    self->power_attempts = 0;
    if (apply_power(self) == G_SOURCE_CONTINUE)
        self->power_timer = g_timeout_add(100, apply_power, self);
}

static gboolean read_desired(Controller *self)
{
    GError *error = NULL;
    GVariant *reply = g_dbus_connection_call_sync(self->bus, "net.connman",
        TECHNOLOGY, "net.connman.Technology", "GetProperties", NULL,
        G_VARIANT_TYPE("(a{sv})"), G_DBUS_CALL_FLAGS_NO_AUTO_START, 2000, NULL, &error);
    if (!reply) {
        g_clear_error(&error);
        return FALSE;
    }
    GVariant *properties = g_variant_get_child_value(reply, 0);
    gboolean powered = FALSE;
    gboolean found = g_variant_lookup(properties, "Powered", "b", &powered);
    g_variant_unref(properties);
    g_variant_unref(reply);
    if (found)
        set_desired(self, powered);
    return found;
}

static gboolean discover_technology(gpointer data)
{
    Controller *self = data;
    if (!self->connman_present || read_desired(self)) {
        self->discovery_timer = 0;
        return G_SOURCE_REMOVE;
    }
    if (++self->discovery_attempts < 40)
        return G_SOURCE_CONTINUE;
    self->discovery_timer = 0;
    fail(self, "connman-wifi-technology-missing");
    return G_SOURCE_REMOVE;
}

static void appeared(GDBusConnection *bus, const gchar *name,
    const gchar *owner, gpointer data)
{
    (void)bus;
    (void)name;
    (void)owner;
    Controller *self = data;
    self->connman_present = TRUE;
    self->discovery_attempts = 0;
    if (!read_desired(self) && !self->discovery_timer)
        self->discovery_timer = g_timeout_add(200, discover_technology, self);
}

static void vanished(GDBusConnection *bus, const gchar *name, gpointer data)
{
    (void)bus;
    (void)name;
    Controller *self = data;
    self->connman_present = FALSE;
    if (self->discovery_timer) {
        g_source_remove(self->discovery_timer);
        self->discovery_timer = 0;
    }
    set_desired(self, FALSE);
}

static void property_changed(GDBusConnection *bus, const gchar *sender,
    const gchar *path, const gchar *interface, const gchar *signal,
    GVariant *parameters, gpointer data)
{
    (void)bus;
    (void)sender;
    (void)path;
    (void)interface;
    (void)signal;
    Controller *self = data;
    const gchar *name;
    GVariant *value;
    g_variant_get(parameters, "(&sv)", &name, &value);
    if (!strcmp(name, "Powered") && g_variant_is_of_type(value, G_VARIANT_TYPE_BOOLEAN))
        set_desired(self, g_variant_get_boolean(value));
    g_variant_unref(value);
}

static gboolean stop(gpointer data)
{
    Controller *self = data;
    g_main_loop_quit(self->loop);
    return G_SOURCE_REMOVE;
}

int main(int argc, char **argv)
{
    (void)argv;
    if (argc != 1)
        return 2;
    setvbuf(stdout, NULL, _IOLBF, 0);
    Controller self = {0};
    GError *error = NULL;
    self.loop = g_main_loop_new(NULL, FALSE);
    self.bus = g_bus_get_sync(G_BUS_TYPE_SYSTEM, NULL, &error);
    self.hal = marble_wifi_hal_new();
    if (!self.bus || !self.hal) {
        g_printerr("marble_wifi_connman_controller=blocked|reason=bus-or-hal-client\n");
        g_clear_error(&error);
        marble_wifi_hal_free(self.hal);
        g_clear_object(&self.bus);
        g_main_loop_unref(self.loop);
        return 1;
    }
    guint subscription = g_dbus_connection_signal_subscribe(self.bus, "net.connman",
        "net.connman.Technology", "PropertyChanged", TECHNOLOGY, NULL,
        G_DBUS_SIGNAL_FLAGS_NONE, property_changed, &self, NULL);
    guint watch = g_bus_watch_name_on_connection(self.bus, "net.connman",
        G_BUS_NAME_WATCHER_FLAGS_NONE, appeared, vanished, &self, NULL);
    g_unix_signal_add(SIGTERM, stop, &self);
    g_unix_signal_add(SIGINT, stop, &self);
    g_print("marble_wifi_connman_controller=ready|policy=observe-powered|backend=android-hidl\n");
    g_main_loop_run(self.loop);
    if (self.power_timer)
        g_source_remove(self.power_timer);
    if (self.discovery_timer)
        g_source_remove(self.discovery_timer);
    g_bus_unwatch_name(watch);
    g_dbus_connection_signal_unsubscribe(self.bus, subscription);
    if (!marble_wifi_hal_set_enabled(self.hal, FALSE))
        self.result = 1;
    marble_wifi_hal_free(self.hal);
    g_object_unref(self.bus);
    g_main_loop_unref(self.loop);
    g_print("marble_wifi_connman_controller=stopped|status=%d\n", self.result);
    return self.result;
}
