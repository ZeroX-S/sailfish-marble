// Keep the D-Bus client alive past ngfd's configured ringtone startup delay.
#include <gio/gio.h>
#include <stdio.h>
#include <string.h>

int main(int argc, char **argv)
{
    if (argc != 2 || (strcmp(argv[1], "ringtone") && strcmp(argv[1], "feedback_press")))
        return 2;
    const char *name = "com.nokia.NonGraphicFeedback1.Backend";
    const char *path = "/com/nokia/NonGraphicFeedback1";
    const char *iface = "com.nokia.NonGraphicFeedback1";
    g_autoptr(GError) error = NULL;
    g_autoptr(GDBusConnection) bus = g_bus_get_sync(G_BUS_TYPE_SYSTEM, NULL, &error);
    if (!bus) { fprintf(stderr, "%s\n", error->message); return 1; }
    GVariant *properties = g_variant_new_array(G_VARIANT_TYPE("(sv)"), NULL, 0);
    g_autoptr(GVariant) reply = g_dbus_connection_call_sync(bus, name, path, iface, "Play",
        g_variant_new("(s@a(sv))", argv[1], properties), G_VARIANT_TYPE("(u)"),
        G_DBUS_CALL_FLAGS_NONE, 3000, NULL, &error);
    if (!reply) { fprintf(stderr, "%s\n", error->message); return 1; }
    guint32 id;
    g_variant_get(reply, "(u)", &id);
    if (!id) return 1;
    printf("ngfd accepted %s as event %u\n", argv[1], id);
    fflush(stdout);
    if (!strcmp(argv[1], "ringtone")) {
        g_usleep(2500000);
        g_autoptr(GVariant) stopped = g_dbus_connection_call_sync(bus, name, path, iface,
            "Stop", g_variant_new("(u)", id), NULL, G_DBUS_CALL_FLAGS_NONE, 3000, NULL, &error);
        if (!stopped) { fprintf(stderr, "%s\n", error->message); return 1; }
    } else {
        g_usleep(300000);
    }
    return 0;
}
