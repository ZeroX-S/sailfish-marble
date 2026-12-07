/* Headless GeoClue provider fixture. The packaged socket, bridge, D-Bus
 * activation descriptor and both systemd managers are exercised unchanged. */
#include <gio/gio.h>
#include <glib-unix.h>
#include <signal.h>
#include <sys/stat.h>
#include <unistd.h>

#define GEOCLUE_NAME "org.freedesktop.Geoclue.Providers.Hybris"
#define GEOCLUE_PATH "/org/freedesktop/Geoclue/Providers/Hybris"

static gboolean quit(gpointer loop)
{
    g_main_loop_quit(loop);
    return G_SOURCE_REMOVE;
}

static void get_status(GDBusConnection *connection, const gchar *sender,
                       const gchar *path, const gchar *interface, const gchar *method,
                       GVariant *parameters, GDBusMethodInvocation *invocation,
                       gpointer data)
{
    (void)connection;
    (void)sender;
    (void)path;
    (void)interface;
    (void)method;
    (void)parameters;
    (void)data;
    g_dbus_method_invocation_return_value(invocation, g_variant_new("(i)", 3));
}

static gboolean same_file(const char *left, const char *right)
{
    struct stat a, b;
    return stat(left, &a) == 0 && stat(right, &b) == 0 &&
        a.st_dev == b.st_dev && a.st_ino == b.st_ino;
}

int main(void)
{
    if (getuid() != 100000 ||
        !same_file("/dev/binder", "/run/marble-p3-hal/binderfs/binder") ||
        !same_file("/dev/hwbinder", "/run/marble-p3-hal/binderfs/hwbinder") ||
        !same_file("/etc/gbinder.conf", "/usr/libexec/marble-modem/gbinder.conf")) {
        g_printerr("GeoClue fixture lacks the private Binder namespace\n");
        return 1;
    }
    GError *error = NULL;
    GDBusConnection *bus = g_bus_get_sync(G_BUS_TYPE_SESSION, NULL, &error);
    if (!bus) {
        g_printerr("%s\n", error->message);
        return 1;
    }
    const char *xml =
        "<node><interface name='org.freedesktop.Geoclue'>"
        "<method name='GetStatus'><arg type='i' direction='out'/></method>"
        "</interface></node>";
    GDBusNodeInfo *node = g_dbus_node_info_new_for_xml(xml, NULL);
    const GDBusInterfaceVTable vtable = {.method_call = get_status};
    guint object = g_dbus_connection_register_object(bus, GEOCLUE_PATH,
                                                     node->interfaces[0], &vtable,
                                                     NULL, NULL, &error);
    if (!object) {
        g_printerr("%s\n", error->message);
        return 1;
    }
    GVariant *reply = g_dbus_connection_call_sync(bus, "org.freedesktop.DBus",
        "/org/freedesktop/DBus", "org.freedesktop.DBus", "RequestName",
        g_variant_new("(su)", GEOCLUE_NAME, 4u), G_VARIANT_TYPE("(u)"),
        G_DBUS_CALL_FLAGS_NONE, 5000, NULL, &error);
    guint32 result = 0;
    if (reply)
        g_variant_get(reply, "(u)", &result);
    if (result != 1) {
        g_printerr("GeoClue fixture could not acquire its session bus name\n");
        return 1;
    }
    GMainLoop *loop = g_main_loop_new(NULL, FALSE);
    g_timeout_add(30000, quit, loop);
    g_unix_signal_add(SIGTERM, quit, loop);
    g_main_loop_run(loop);
    g_dbus_connection_close_sync(bus, NULL, NULL);
    return 0;
}
