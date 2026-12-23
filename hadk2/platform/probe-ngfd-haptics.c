#include <gio/gio.h>
#include <stdio.h>

int main(int argc, char **argv)
{
    if (argc != 2) {
        fprintf(stderr, "usage: %s FEEDBACK_EVENT\n", argv[0]);
        return 2;
    }

    GError *error = NULL;
    GDBusConnection *bus = g_bus_get_sync(G_BUS_TYPE_SYSTEM, NULL, &error);
    if (!bus) {
        fprintf(stderr, "connect to the system bus: %s\n", error->message);
        g_error_free(error);
        return 1;
    }

    GVariant *properties = g_variant_new_array(G_VARIANT_TYPE("(sv)"), NULL, 0);
    GVariant *reply = g_dbus_connection_call_sync(
        bus, "com.nokia.NonGraphicFeedback1.Backend", "/com/nokia/NonGraphicFeedback1",
        "com.nokia.NonGraphicFeedback1", "Play",
        g_variant_new("(s@a(sv))", argv[1], properties),
        G_VARIANT_TYPE("(u)"), G_DBUS_CALL_FLAGS_NONE, 3000, NULL, &error);
    if (!reply) {
        fprintf(stderr, "request haptic feedback: %s\n", error->message);
        g_error_free(error);
        g_object_unref(bus);
        return 1;
    }

    unsigned int id;
    g_variant_get(reply, "(u)", &id);
    g_variant_unref(reply);
    /* ngfd stops a request if the D-Bus client exits before playback finishes. */
    g_usleep(300000);
    g_object_unref(bus);
    printf("marble_ngfd_haptics=requested|id=%u\n", id);
    return id == 0;
}
