/* Keep the requesting D-Bus peer alive until the daemon acknowledges capture. */
#include <gio/gio.h>
#include <stdio.h>
#include <string.h>

#define IFACE "org.sailfishos.fingerprint1"
#define OBJECT "/org/sailfishos/fingerprint1"
static gboolean added, identified, rejected;
static GDBusConnection *bus;

static void signal_cb(GDBusConnection *c, const gchar *sender, const gchar *path,
    const gchar *iface, const gchar *name, GVariant *data, gpointer unused)
{
    (void)c; (void)sender; (void)path; (void)iface; (void)unused;
    if (!strcmp(name, "ErrorInfo") || !strcmp(name, "Aborted")) rejected = TRUE;
    if ((!strcmp(name, "Added") || !strcmp(name, "Identified")) &&
        g_variant_is_of_type(data, G_VARIANT_TYPE("(s)"))) {
        const char *key;
        g_variant_get(data, "(&s)", &key);
        if (!strcmp(key, "trial")) {
            if (!strcmp(name, "Added")) added = TRUE;
            else identified = TRUE;
            puts(name);
        }
    }
}
static gboolean call(const char *name, GVariant *args)
{
    GError *error = NULL;
    GVariant *v = g_dbus_connection_call_sync(bus, IFACE, OBJECT, IFACE, name,
        args, G_VARIANT_TYPE("(i)"), G_DBUS_CALL_FLAGS_NONE, 5000, NULL, &error);
    gint code = -1;
    if (v) { g_variant_get(v, "(i)", &code); g_variant_unref(v); }
    g_clear_error(&error);
    printf("%s result=%d\n", name, code);
    return code == 0;
}
static gboolean wait_signal(gboolean *seen)
{
    gint64 end = g_get_monotonic_time() + 12 * G_TIME_SPAN_SECOND;
    while (!*seen && g_get_monotonic_time() < end) {
        while (g_main_context_iteration(NULL, FALSE)) {}
        g_usleep(20000);
    }
    return *seen;
}
int main(int argc, char **argv)
{
    bus = g_bus_get_sync(G_BUS_TYPE_SYSTEM, NULL, NULL);
    if (!bus) return 1;
    g_dbus_connection_signal_subscribe(bus, IFACE, IFACE, NULL, OBJECT, NULL,
        G_DBUS_SIGNAL_FLAGS_NONE, signal_cb, NULL, NULL);
    if (argc == 2 && !strcmp(argv[1], "bad-mac")) {
        if (!call("Enroll", g_variant_new("(s)", "badmac"))) return 1;
        return !wait_signal(&rejected);
    }
    return !(call("Enroll", g_variant_new("(s)", "trial")) && wait_signal(&added) &&
             call("Identify", NULL) && wait_signal(&identified));
}
