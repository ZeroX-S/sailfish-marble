#include <gio/gio.h>
#include <stdio.h>

#define BLUEZ "org.bluez"
#define ADAPTER "org.bluez.Adapter1"
#define PROPERTIES "org.freedesktop.DBus.Properties"
#define OBJECT_MANAGER "org.freedesktop.DBus.ObjectManager"

static GVariant *bluez(GDBusConnection *bus, const char *path, const char *iface,
    const char *method, GVariant *args, const GVariantType *reply_type)
{
    GError *error = NULL;
    GVariant *reply = g_dbus_connection_call_sync(bus, BLUEZ, path, iface, method,
        args, reply_type, G_DBUS_CALL_FLAGS_NO_AUTO_START, 3500, NULL, &error);
    if (!reply) {
        fprintf(stderr, "%s: %s\n", method, error->message);
        g_error_free(error);
    }
    return reply;
}

static gboolean set_powered(GDBusConnection *bus, const char *path, gboolean powered)
{
    GVariant *reply = bluez(bus, path, PROPERTIES, "Set",
        g_variant_new("(ssv)", ADAPTER, "Powered", g_variant_new_boolean(powered)), NULL);
    if (!reply) return FALSE;
    g_variant_unref(reply);
    return TRUE;
}

static gboolean status_is(GDBusConnection *bus, const char *path, const char *property, gboolean expected)
{
    GVariant *reply = bluez(bus, path, PROPERTIES, "Get", g_variant_new("(ss)", ADAPTER, property),
        G_VARIANT_TYPE("(v)"));
    if (!reply) return FALSE;
    GVariant *value;
    g_variant_get(reply, "(v)", &value);
    gboolean matches = g_variant_is_of_type(value, G_VARIANT_TYPE_BOOLEAN) && g_variant_get_boolean(value) == expected;
    g_variant_unref(value);
    g_variant_unref(reply);
    return matches;
}

static gboolean has_network_profile(GDBusConnection *bus, const char *path)
{
    GVariant *reply = bluez(bus, "/", OBJECT_MANAGER, "GetManagedObjects", NULL,
        G_VARIANT_TYPE("(a{oa{sa{sv}}})"));
    if (!reply) return FALSE;
    GVariant *objects = g_variant_get_child_value(reply, 0);
    GVariant *adapter = g_variant_lookup_value(objects, path, NULL);
    GVariant *network = adapter ? g_variant_lookup_value(adapter, "org.bluez.NetworkServer1", NULL) : NULL;
    gboolean advertised = network != NULL;
    g_clear_pointer(&network, g_variant_unref);
    g_clear_pointer(&adapter, g_variant_unref);
    g_variant_unref(objects);
    g_variant_unref(reply);
    return advertised;
}

static gboolean end_watch(void *data)
{
    g_main_loop_quit(data);
    return G_SOURCE_REMOVE;
}

static void on_device(GDBusConnection *bus, const gchar *sender, const gchar *object,
    const gchar *iface, const gchar *signal, GVariant *parameters, gpointer data)
{
    (void)bus; (void)sender; (void)object; (void)iface; (void)signal;
    unsigned int *count = data;
    GVariant *interfaces = g_variant_get_child_value(parameters, 1);
    GVariant *device = g_variant_lookup_value(interfaces, "org.bluez.Device1", NULL);
    if (device) {
        ++*count;
        g_variant_unref(device);
    }
    g_variant_unref(interfaces);
}

int main(int argc, char **argv)
{
    if (argc != 2 || !g_variant_is_object_path(argv[1])) return 2;
    const char *path = argv[1];
    GError *error = NULL;
    GDBusConnection *bus = g_bus_get_sync(G_BUS_TYPE_SYSTEM, NULL, &error);
    if (!bus) {
        fprintf(stderr, "system bus: %s\n", error->message);
        g_error_free(error);
        return 1;
    }
    gboolean restore_off = status_is(bus, path, "Powered", FALSE);
    if (!restore_off && !status_is(bus, path, "Powered", TRUE)) {
        g_object_unref(bus);
        return 1;
    }
    if (restore_off && !set_powered(bus, path, TRUE)) {
        g_object_unref(bus);
        return 1;
    }

    unsigned int device_events = 0;
    guint subscription = g_dbus_connection_signal_subscribe(bus, BLUEZ, OBJECT_MANAGER, "InterfacesAdded",
        "/", NULL, G_DBUS_SIGNAL_FLAGS_NONE, on_device, &device_events, NULL);
    gboolean started = FALSE, discovering = FALSE, stopped = FALSE;
    GVariant *reply = NULL;
    gboolean powered = status_is(bus, path, "Powered", TRUE);
    gboolean network = has_network_profile(bus, path);
    if (powered) {
        reply = bluez(bus, path, ADAPTER, "StartDiscovery", NULL, NULL);
        if (reply) {
            started = TRUE;
            g_variant_unref(reply);
            discovering = status_is(bus, path, "Discovering", TRUE);
            GMainLoop *loop = g_main_loop_new(NULL, FALSE);
            g_timeout_add_seconds(6, end_watch, loop);
            g_main_loop_run(loop);
            g_main_loop_unref(loop);
            reply = bluez(bus, path, ADAPTER, "StopDiscovery", NULL, NULL);
            if (reply) {
                g_variant_unref(reply);
                stopped = status_is(bus, path, "Discovering", FALSE);
            }
        }
    }
    g_dbus_connection_signal_unsubscribe(bus, subscription);
    gboolean restored = !restore_off || (set_powered(bus, path, FALSE) && status_is(bus, path, "Powered", FALSE));
    g_object_unref(bus);
    gboolean passed = powered && started && discovering && stopped && restored;
    printf("marble_bluez_discovery=%s|powered=%d|start=%d|discovering=%d|stop=%d|new_devices=%u|restored=%d\n",
        passed ? "ready" : "blocked", powered, started, discovering, stopped, device_events, restored);
    printf("marble_bluez_bnep=%s|interface=org.bluez.NetworkServer1\n", network ? "ready" : "blocked");
    return !passed || !network;
}
