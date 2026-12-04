// Use one session-bus connection so the GeoClue provider retains our reference.
#include <gio/gio.h>
#include <math.h>
#include <stdio.h>

static GVariant *call(GDBusConnection *bus, const char *interface, const char *method,
                      const GVariantType *type, GError **error)
{
    return g_dbus_connection_call_sync(bus, "org.freedesktop.Geoclue.Providers.Hybris",
        "/org/freedesktop/Geoclue/Providers/Hybris", interface, method, NULL, type,
        G_DBUS_CALL_FLAGS_NONE, 3000, NULL, error);
}

int main(void)
{
    const char *provider = "org.freedesktop.Geoclue";
    GError *error = NULL;
    GDBusConnection *bus = g_bus_get_sync(G_BUS_TYPE_SESSION, NULL, &error);
    if (!bus) goto fail;
    const gint64 start = g_get_real_time() / G_USEC_PER_SEC;
    const gint64 end = g_get_monotonic_time() + 180 * G_USEC_PER_SEC;
    GVariant *ref = call(bus, provider, "AddReference", G_VARIANT_TYPE_UNIT, &error);
    if (!ref) goto fail;
    g_variant_unref(ref);
    gint32 previous = -1;
    gboolean passed = FALSE;
    do {
        GVariant *reply = call(bus, "org.freedesktop.Geoclue.Position", "GetPosition",
                              G_VARIANT_TYPE("(iiddd(idd))"), &error);
        if (reply) {
            gint32 fields, stamp, level;
            double lat, lon, alt, horizontal, vertical;
            g_variant_get(reply, "(iiddd(idd))", &fields, &stamp, &lat, &lon, &alt,
                          &level, &horizontal, &vertical);
            g_variant_unref(reply);
            if ((fields & 3) == 3 && stamp >= start && stamp <= g_get_real_time()/G_USEC_PER_SEC + 1 &&
                isfinite(lat) && fabs(lat) <= 90 && isfinite(lon) && fabs(lon) <= 180) {
                if (previous >= 0 && stamp > previous) {
                    printf("GeoClue received two fresh fixes, interval %d s\n", stamp - previous);
                    passed = TRUE;
                    break;
                }
                previous = stamp;
            }
        }
        g_clear_error(&error); // No fix yet is expected during a cold start.
        g_usleep(2 * G_USEC_PER_SEC);
    } while (g_get_monotonic_time() < end);
    ref = call(bus, provider, "RemoveReference", G_VARIANT_TYPE_UNIT, &error);
    if (!ref) goto fail;
    g_variant_unref(ref);
    g_object_unref(bus);
    if (!passed) fputs("No pair of fresh GNSS fixes in 180 s\n", stderr);
    return passed ? 0 : 1;
fail:
    fprintf(stderr, "GeoClue call failed: %s\n", error ? error->message : "unknown");
    g_clear_error(&error);
    if (bus) g_object_unref(bus);
    return 1;
}
