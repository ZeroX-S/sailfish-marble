#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <glib-unix.h>
#include <limits.h>
#include <linux/uinput.h>
#include <math.h>
#include <signal.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <unistd.h>

#include "libssc-sensor-accelerometer.h"
#include "libssc-sensor-gyroscope.h"
#include "libssc-sensor-light.h"
#include "libssc-sensor-magnetometer.h"
#include "libssc-sensor-proximity.h"

#define GRAVITY 9.80665
#define MILLIDEGREES_PER_RADIAN (180000.0 / G_PI)

enum sensor_kind { ACCELEROMETER, LIGHT, PROXIMITY, GYROSCOPE, MAGNETOMETER };

struct sensor_spec {
    const char *key;
    const char *name;
    unsigned int dimensions;
    unsigned short axes[3];
    int minimum;
    int maximum;
    double scale;
};

static const struct sensor_spec sensors[] = {
    [ACCELEROMETER] = {"accelerometer", "Marble SSC Accelerometer", 3, {ABS_X, ABS_Y, ABS_Z},
        -16000, 16000, 1000.0 / GRAVITY},
    [LIGHT] = {"light", "Marble SSC Ambient Light", 1, {ABS_MISC}, 0, INT_MAX, 1},
    [PROXIMITY] = {"proximity", "Marble SSC Proximity", 1, {ABS_DISTANCE}, 0, 1, 1},
    [GYROSCOPE] = {"gyroscope", "Marble SSC Gyroscope", 3, {ABS_X, ABS_Y, ABS_Z},
        -INT_MAX, INT_MAX, MILLIDEGREES_PER_RADIAN},
    [MAGNETOMETER] = {"magnetometer", "Marble SSC Magnetometer", 3, {ABS_X, ABS_Y, ABS_Z},
        -INT_MAX, INT_MAX, 1000},
};

struct bridge {
    const struct sensor_spec *spec;
    GMainLoop *loop;
    int fd;
    gboolean saw_sample;
    gboolean failed;
    int cached[3];
};

static gboolean stop(void *data)
{
    struct bridge *bridge = data;
    g_main_loop_quit(bridge->loop);
    return G_SOURCE_CONTINUE;
}

static gboolean emit_sample(struct bridge *bridge)
{
    struct input_event events[5] = {0};
    unsigned int used = bridge->spec->dimensions;
    for (unsigned int i = 0; i < used; ++i) {
        events[i] = (struct input_event){.type = EV_ABS, .code = bridge->spec->axes[i],
            .value = bridge->cached[i]};
    }
    /* Keep a complete evdev packet even when the kernel suppresses unchanged ABS values. */
    events[used++] = (struct input_event){.type = EV_MSC, .code = MSC_TIMESTAMP,
        .value = (int)(g_get_monotonic_time() & INT_MAX)};
    events[used++] = (struct input_event){.type = EV_SYN, .code = SYN_REPORT};
    const size_t size = used * sizeof(events[0]);
    ssize_t count;
    do {
        count = write(bridge->fd, events, size);
    } while (count < 0 && errno == EINTR);
    if (count != (ssize_t)size) {
        perror("write uinput frame");
        bridge->failed = TRUE;
        g_main_loop_quit(bridge->loop);
        return FALSE;
    }
    return TRUE;
}

static void record_sample(struct bridge *bridge, const float values[3])
{
    for (unsigned int i = 0; i < bridge->spec->dimensions; ++i) {
        if (!isfinite(values[i])) return;
        double scaled = CLAMP(values[i] * bridge->spec->scale, bridge->spec->minimum,
            bridge->spec->maximum);
        bridge->cached[i] = lround(scaled);
    }
    if (emit_sample(bridge) && !bridge->saw_sample) {
        bridge->saw_sample = TRUE;
        g_print("marble_%s_evdev=sample|value=%d,%d,%d\n", bridge->spec->key,
            bridge->cached[0], bridge->cached[1], bridge->cached[2]);
    }
}

static void vector_measurement(SSCSensor *sensor, float x, float y, float z, void *data)
{
    (void)sensor;
    const float values[] = {x, y, z};
    record_sample(data, values);
}

static void light_measurement(SSCSensorLight *sensor, float lux, void *data)
{
    (void)sensor;
    const float values[] = {lux, 0, 0};
    record_sample(data, values);
}

static void proximity_measurement(SSCSensorProximity *sensor, gboolean near, void *data)
{
    (void)sensor;
    const float values[] = {near ? 0 : 1, 0, 0};
    record_sample(data, values);
}

static gboolean replay_state(void *data)
{
    struct bridge *bridge = data;
    if (bridge->saw_sample && !bridge->failed) emit_sample(bridge);
    return G_SOURCE_CONTINUE;
}

static int create_input(const char *path, enum sensor_kind kind)
{
    const struct sensor_spec *spec = &sensors[kind];
    int fd = open(path, O_WRONLY | O_CLOEXEC | O_NOFOLLOW);
    if (fd < 0) return -1;
    if (ioctl(fd, UI_SET_EVBIT, EV_ABS) < 0 || ioctl(fd, UI_SET_EVBIT, EV_MSC) < 0 ||
            ioctl(fd, UI_SET_MSCBIT, MSC_TIMESTAMP) < 0)
        goto failed;
    if (kind == ACCELEROMETER && ioctl(fd, UI_SET_PROPBIT, INPUT_PROP_ACCELEROMETER) < 0)
        goto failed;
    for (unsigned int i = 0; i < spec->dimensions; ++i) {
        struct uinput_abs_setup input = {.code = spec->axes[i],
            .absinfo = {.minimum = spec->minimum, .maximum = spec->maximum}};
        if (ioctl(fd, UI_SET_ABSBIT, input.code) < 0 || ioctl(fd, UI_ABS_SETUP, &input) < 0)
            goto failed;
    }
    struct uinput_setup device = {.id = {.bustype = BUS_VIRTUAL}};
    g_strlcpy(device.name, spec->name, sizeof(device.name));
    if (ioctl(fd, UI_DEV_SETUP, &device) < 0 || ioctl(fd, UI_DEV_CREATE) < 0)
        goto failed;
    return fd;

failed:
    close(fd);
    return -1;
}

static SSCSensor *new_sensor(enum sensor_kind kind, GError **error)
{
    switch (kind) {
    case ACCELEROMETER: return SSC_SENSOR(ssc_sensor_accelerometer_new_sync(NULL, error));
    case LIGHT: return SSC_SENSOR(ssc_sensor_light_new_sync(NULL, error));
    case PROXIMITY: return SSC_SENSOR(ssc_sensor_proximity_new_sync(NULL, error));
    case GYROSCOPE: return SSC_SENSOR(ssc_sensor_gyroscope_new_sync(NULL, error));
    case MAGNETOMETER: return SSC_SENSOR(ssc_sensor_magnetometer_new_sync(NULL, error));
    }
    return NULL;
}

static gboolean open_sensor(SSCSensor *sensor, enum sensor_kind kind, GError **error)
{
    switch (kind) {
    case ACCELEROMETER: return ssc_sensor_accelerometer_open_sync(SSC_SENSOR_ACCELEROMETER(sensor), NULL, error);
    case LIGHT: return ssc_sensor_light_open_sync(SSC_SENSOR_LIGHT(sensor), NULL, error);
    case PROXIMITY: return ssc_sensor_proximity_open_sync(SSC_SENSOR_PROXIMITY(sensor), NULL, error);
    case GYROSCOPE: return ssc_sensor_gyroscope_open_sync(SSC_SENSOR_GYROSCOPE(sensor), NULL, error);
    case MAGNETOMETER: return ssc_sensor_magnetometer_open_sync(SSC_SENSOR_MAGNETOMETER(sensor), NULL, error);
    }
    return FALSE;
}

static gboolean close_sensor(SSCSensor *sensor, enum sensor_kind kind, GError **error)
{
    switch (kind) {
    case ACCELEROMETER: return ssc_sensor_accelerometer_close_sync(SSC_SENSOR_ACCELEROMETER(sensor), NULL, error);
    case LIGHT: return ssc_sensor_light_close_sync(SSC_SENSOR_LIGHT(sensor), NULL, error);
    case PROXIMITY: return ssc_sensor_proximity_close_sync(SSC_SENSOR_PROXIMITY(sensor), NULL, error);
    case GYROSCOPE: return ssc_sensor_gyroscope_close_sync(SSC_SENSOR_GYROSCOPE(sensor), NULL, error);
    case MAGNETOMETER: return ssc_sensor_magnetometer_close_sync(SSC_SENSOR_MAGNETOMETER(sensor), NULL, error);
    }
    return FALSE;
}

int main(int argc, char **argv)
{
    if (argc < 2 || argc > 3) return 2;
    unsigned int selection = 0;
    if (argc == 3) {
        for (; selection < G_N_ELEMENTS(sensors); ++selection) {
            if (strcmp(argv[2], sensors[selection].key) == 0) break;
        }
        if (selection == G_N_ELEMENTS(sensors)) return 2;
    }
    enum sensor_kind kind = selection;
    struct bridge bridge = {.spec = &sensors[kind], .fd = create_input(argv[1], kind)};
    if (bridge.fd < 0) {
        perror("create accelerometer uinput");
        return 1;
    }
    int result = 1;
    char sysname[64];
    GError *error = NULL;
    bridge.loop = g_main_loop_new(NULL, FALSE);
    SSCSensor *sensor = new_sensor(kind, &error);
    if (sensor) {
        GCallback callback = G_CALLBACK(vector_measurement);
        if (kind == LIGHT) callback = G_CALLBACK(light_measurement);
        if (kind == PROXIMITY) callback = G_CALLBACK(proximity_measurement);
        g_signal_connect(sensor, "measurement", callback, &bridge);
        if (open_sensor(sensor, kind, &error)) {
            if (ioctl(bridge.fd, UI_GET_SYSNAME(sizeof(sysname)), sysname) >= 0) {
                guint term = g_unix_signal_add(SIGTERM, stop, &bridge);
                guint intr = g_unix_signal_add(SIGINT, stop, &bridge);
                guint replay = 0;
                if (kind == LIGHT || kind == PROXIMITY) replay = g_timeout_add(500, replay_state, &bridge);
                g_print("marble_%s_evdev=ready|device=%s\n", bridge.spec->key, sysname);
                g_main_loop_run(bridge.loop);
                if (replay) g_source_remove(replay);
                g_source_remove(term);
                g_source_remove(intr);
                result = !bridge.saw_sample || bridge.failed;
            } else {
                perror("read accelerometer input sysname");
            }
            if (!close_sensor(sensor, kind, &error)) result = 1;
        }
        g_object_unref(sensor);
    }
    if (error) {
        fprintf(stderr, "%s\n", error->message);
        g_error_free(error);
    }
    g_main_loop_unref(bridge.loop);
    ioctl(bridge.fd, UI_DEV_DESTROY);
    close(bridge.fd);
    return result;
}
