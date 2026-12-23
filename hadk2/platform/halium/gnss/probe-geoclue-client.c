// SPDX-License-Identifier: GPL-2.0-only
#include <gio/gio.h>
#include <string.h>

static GVariant *provider_call(GDBusConnection *connection, const char *member,
                              const GVariantType *reply_type, gint timeout_ms, GError **error)
{
    return g_dbus_connection_call_sync(connection, "org.freedesktop.Geoclue.Providers.Hybris",
        "/org/freedesktop/Geoclue/Providers/Hybris", "org.freedesktop.Geoclue", member,
        NULL, reply_type, G_DBUS_CALL_FLAGS_NONE, timeout_ms, NULL, error);
}

static gboolean fresh_position(GDBusConnection *bus)
{
    g_autoptr(GVariant) position = g_dbus_connection_call_sync(bus,
        "org.freedesktop.Geoclue.Providers.Hybris", "/org/freedesktop/Geoclue/Providers/Hybris",
        "org.freedesktop.Geoclue.Position", "GetPosition", NULL, G_VARIANT_TYPE("(iiddd(idd))"),
        G_DBUS_CALL_FLAGS_NONE, 3500, NULL, NULL);
    if (!position)
        return FALSE;

    gint32 fields;
    gint32 timestamp;
    gdouble latitude;
    gdouble longitude;
    g_variant_get_child(position, 0, "i", &fields);
    g_variant_get_child(position, 1, "i", &timestamp);
    g_variant_get_child(position, 2, "d", &latitude);
    g_variant_get_child(position, 3, "d", &longitude);
    gint64 age = g_get_real_time() / G_USEC_PER_SEC - timestamp;
    return (fields & 3) == 3 && timestamp > 0 && age >= -5 && age <= 15 &&
           latitude >= -90 && latitude <= 90 && longitude >= -180 && longitude <= 180;
}

int main(int argc, char **argv)
{
    const gboolean wait_for_fix = argc == 2 && strcmp(argv[1], "--fix") == 0;
    const gboolean activate = wait_for_fix || (argc == 2 && strcmp(argv[1], "--observe") == 0);
    if (argc > 1 && !activate)
        return 2;

    g_autoptr(GError) error = NULL;
    g_autoptr(GDBusConnection) bus = g_bus_get_sync(G_BUS_TYPE_SESSION, NULL, &error);
    if (!bus) {
        g_printerr("GeoClue session bus unavailable: %s\n", error->message);
        return 1;
    }

    g_autoptr(GVariant) provider = provider_call(bus, "GetProviderInfo", G_VARIANT_TYPE("(ss)"), 3500, &error);
    if (!provider) {
        g_printerr("GeoClue provider unavailable: %s\n", error->message);
        return 1;
    }
    gint result = 0;
    gboolean acquiring = FALSE;
    gboolean fixed = FALSE;
    gint32 last_status = -1;
    if (activate) {
        g_autoptr(GVariant) reference = provider_call(bus, "AddReference", G_VARIANT_TYPE("()"), 3500, &error);
        if (!reference) {
            g_printerr("GeoClue reference failed: %s\n", error->message);
            return 1;
        }
    }

    gint64 deadline = g_get_monotonic_time() + (wait_for_fix ? 70 : 12) * G_USEC_PER_SEC;
    do {
        /* AddReference can trigger synchronous HAL initialization in GeoClue. */
        g_autoptr(GVariant) reply = provider_call(bus, "GetStatus", G_VARIANT_TYPE("(i)"),
            wait_for_fix && last_status < 0 ? 22000 : 3500, &error);
        if (!reply) {
            g_printerr("GeoClue status unavailable: %s\n", error->message);
            g_clear_error(&error);
            result = 1;
            break;
        }
        gint32 status = -1;
        g_variant_get(reply, "(i)", &status);
        if (status != last_status) {
            last_status = status;
            g_print("marble_halium_geoclue_status=%d\n", status);
        }
        if (status == 2 || status == 3)
            acquiring = TRUE;
        if (wait_for_fix && status == 3 && fresh_position(bus)) {
            fixed = TRUE;
            break;
        }
        if (!activate || (!wait_for_fix && status == 3))
            break;
        if (g_get_monotonic_time() < deadline)
            g_usleep(G_USEC_PER_SEC);
    } while (g_get_monotonic_time() < deadline);
    if (wait_for_fix) {
        gint32 used = 0;
        g_autoptr(GVariant) satellites = g_dbus_connection_call_sync(bus,
            "org.freedesktop.Geoclue.Providers.Hybris", "/org/freedesktop/Geoclue/Providers/Hybris",
            "org.freedesktop.Geoclue.Satellite", "GetSatellite", NULL, G_VARIANT_TYPE("(iiiaia(iiii))"),
            G_DBUS_CALL_FLAGS_NONE, 3500, NULL, NULL);
        if (satellites) {
            gint32 visible;
            g_variant_get_child(satellites, 1, "i", &used);
            g_variant_get_child(satellites, 2, "i", &visible);
            g_print("marble_halium_geoclue_satellites|visible=%d|used=%d\n", visible, used);
        }
        if (fixed && used > 0) {
            g_print("marble_halium_geoclue_positioning=ready|fix=yes\n");
        } else {
            g_printerr("marble_halium_geoclue_positioning=blocked|reason=%s|status=%d\n",
                acquiring ? "no-fresh-satellite-fix" : "not-acquiring", last_status);
            result = 1;
        }
    }
    if (activate) {
        g_autoptr(GVariant) reference = provider_call(bus, "RemoveReference", G_VARIANT_TYPE("()"), 3500, &error);
        if (!reference) {
            g_printerr("GeoClue reference cleanup failed: %s\n", error->message);
            result = 1;
        }
    }
    return result;
}
