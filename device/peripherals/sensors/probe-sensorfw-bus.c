#define _GNU_SOURCE
#include <gio/gio.h>
#include <grp.h>
#include <pwd.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

#define SERVICE "com.nokia.SensorService"
#define MANAGER "/SensorManager"
#define MANAGER_IFACE "local.SensorManager"

enum sensor_kind { ACCELEROMETER, ORIENTATION, ALS, PROXIMITY, GYROSCOPE, MAGNETOMETER, COMPASS };

struct sensor {
    const char *name;
    const char *iface;
    const char *property;
    const char *signature;
};

static const struct sensor sensors[] = {
    [ACCELEROMETER] = {"accelerometer", "local.AccelerometerSensor", "xyz", "(tddd)"},
    [ORIENTATION] = {"orientation", "local.OrientationSensor", "orientation", "(tu)"},
    [ALS] = {"als", "local.ALSSensor", "lux", "(tu)"},
    [PROXIMITY] = {"proximity", "local.ProximitySensor", "proximityReflectance", "(tub)"},
    [GYROSCOPE] = {"gyroscope", "local.GyroscopeSensor", "value", "(tddd)"},
    [MAGNETOMETER] = {"magnetometer", "local.MagnetometerSensor", "magneticField", "(tiiiiiii)"},
    [COMPASS] = {"compass", "local.CompassSensor", "value", "(tiiii)"},
};

static GVariant *call(GDBusConnection *bus, const char *path, const char *iface, const char *method,
    GVariant *arguments, const char *reply_type)
{
    g_autoptr(GError) error = NULL;
    GVariant *reply = g_dbus_connection_call_sync(bus, SERVICE, path, iface, method, arguments,
        G_VARIANT_TYPE(reply_type), G_DBUS_CALL_FLAGS_NO_AUTO_START, 2000, NULL, &error);
    if (!reply) g_printerr("%s %s: %s\n", path, method, error->message);
    return reply;
}

static gboolean call_boolean(GDBusConnection *bus, const char *path, const char *iface,
    const char *method, GVariant *arguments)
{
    g_autoptr(GVariant) reply = call(bus, path, iface, method, arguments, "(b)");
    gboolean accepted = FALSE;
    if (reply) g_variant_get(reply, "(b)", &accepted);
    return accepted;
}

static gboolean physical_sample(enum sensor_kind kind, GVariant *sample)
{
    switch (kind) {
    case ACCELEROMETER: {
        double x, y, z;
        g_variant_get(sample, "(tddd)", NULL, &x, &y, &z);
        return x * x + y * y + z * z > 400000;
    }
    case ORIENTATION: {
        guint32 orientation;
        g_variant_get_child(sample, 1, "u", &orientation);
        return orientation > 0;
    }
    case MAGNETOMETER: {
        gint32 x, y, z;
        g_variant_get(sample, "(tiiiiiii)", NULL, NULL, &x, &y, &z, NULL, NULL, NULL);
        return x || y || z;
    }
    case COMPASS: {
        gint32 heading;
        g_variant_get_child(sample, 1, "i", &heading);
        return heading >= 0 && heading < 360;
    }
    case PROXIMITY: {
        guint32 distance;
        gboolean near;
        g_variant_get(sample, "(tub)", NULL, &distance, &near);
        return distance == (near ? 0U : 1U);
    }
    case ALS:
    case GYROSCOPE:
        return TRUE;
    }
    return FALSE;
}

static gboolean read_samples(GDBusConnection *bus, const char *path, enum sensor_kind kind)
{
    const struct sensor *sensor = &sensors[kind];
    const gboolean streaming = kind == ACCELEROMETER || kind == GYROSCOPE || kind == MAGNETOMETER;
    guint64 previous = 0;
    for (unsigned int attempt = 0; attempt < 10; ++attempt) {
        g_autoptr(GVariant) reply = call(bus, path, "org.freedesktop.DBus.Properties", "Get",
            g_variant_new("(ss)", sensor->iface, sensor->property), "(v)");
        if (!reply) return FALSE;
        g_autoptr(GVariant) sample = NULL;
        g_variant_get(reply, "(v)", &sample);
        if (!g_variant_is_of_type(sample, G_VARIANT_TYPE(sensor->signature))) {
            g_printerr("%s has sample type %s, expected %s\n", path,
                g_variant_get_type_string(sample), sensor->signature);
            return FALSE;
        }
        guint64 timestamp;
        g_variant_get_child(sample, 0, "t", &timestamp);
        if (timestamp > previous && physical_sample(kind, sample)) {
            if (!streaming || previous) {
                g_autofree char *value = g_variant_print(sample, TRUE);
                g_print("marble_sensorfw_value=%s|payload=%s\n", sensor->name, value);
                return TRUE;
            }
            previous = timestamp;
        }
        g_usleep(250000);
    }
    return FALSE;
}

static gboolean probe_sensor(GDBusConnection *bus, enum sensor_kind kind)
{
    const struct sensor *sensor = &sensors[kind];
    g_autofree char *name = g_strconcat(sensor->name, "sensor", NULL);
    g_autofree char *path = g_strconcat(MANAGER, "/", name, NULL);
    if (!call_boolean(bus, MANAGER, MANAGER_IFACE, "loadPlugin", g_variant_new("(s)", name)))
        return FALSE;

    const gint64 pid = getpid();
    g_autoptr(GVariant) requested = call(bus, MANAGER, MANAGER_IFACE, "requestSensor",
        g_variant_new("(sx)", name, pid), "(i)");
    gint32 session = -1;
    if (requested) g_variant_get(requested, "(i)", &session);
    if (session < 0) return FALSE;

    g_autoptr(GVariant) started = call(bus, path, sensor->iface, "start",
        g_variant_new("(i)", session), "()");
    gboolean received = started && read_samples(bus, path, kind);
    if (started) {
        g_autoptr(GVariant) stopped = call(bus, path, sensor->iface, "stop",
            g_variant_new("(i)", session), "()");
        if (!stopped) received = FALSE;
    }
    gboolean released = call_boolean(bus, MANAGER, MANAGER_IFACE, "releaseSensor",
        g_variant_new("(six)", name, session, pid));
    return received && released;
}

int main(int argc, char **argv)
{
    if (argc > 2 || (argc == 2 && strcmp(argv[1], "--as-defaultuser"))) return 2;
    if (argc == 2) {
        const struct passwd *user = getpwnam("defaultuser");
        if (!user || !user->pw_uid || setgroups(0, NULL) < 0 || setgid(user->pw_gid) < 0 ||
                setuid(user->pw_uid) < 0) {
            g_printerr("Could not run sensor probe as defaultuser\n");
            return 1;
        }
    }

    g_autoptr(GError) error = NULL;
    g_autoptr(GDBusConnection) bus = g_bus_get_sync(G_BUS_TYPE_SYSTEM, NULL, &error);
    if (!bus) {
        g_printerr("Could not connect to the sensor bus: %s\n", error->message);
        return 1;
    }
    int failed = 0;
    for (unsigned int kind = 0; kind < G_N_ELEMENTS(sensors); ++kind) {
        gboolean ready = probe_sensor(bus, kind);
        g_print("marble_sensorfw=%s|sensor=%s\n", ready ? "ready" : "blocked", sensors[kind].name);
        if (!ready) failed = 1;
    }
    return failed;
}
