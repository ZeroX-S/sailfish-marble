#include <gbinder.h>

#define SENSORS "android.hardware.sensors@2.0::ISensors"

/* The base 2.0 method returns the Android sensors@1.0 SensorInfo layout. */
struct sensor_info {
    gint32 handle;
    GBinderHidlString name;
    GBinderHidlString vendor;
    gint32 version;
    gint32 type;
    GBinderHidlString type_string;
    float max_range;
    float resolution;
    float power;
    gint32 min_delay;
    guint32 fifo_reserved;
    guint32 fifo_max;
    GBinderHidlString permission;
    gint32 max_delay;
    guint32 flags;
};

G_STATIC_ASSERT(sizeof(struct sensor_info) == 112);

int main(void)
{
    GBinderServiceManager *manager = gbinder_servicemanager_new("/dev/hwbinder");
    if (!manager)
        return 1;

    int status = -1;
    GBinderRemoteObject *object = gbinder_servicemanager_get_service_sync(manager,
        SENSORS "/default", &status);
    if (!object || status) {
        g_printerr("marble_sensors_hidl=blocked|reason=missing-service|status=%d\n", status);
        gbinder_servicemanager_unref(manager);
        return 1;
    }

    GBinderClient *client = gbinder_client_new(object, SENSORS);
    GBinderRemoteReply *reply = gbinder_client_transact_sync_reply(client, 1, NULL, &status);
    GBinderReader reader;
    gint32 exception = -1;
    gsize count = 0;
    const struct sensor_info *sensors = NULL;
    if (reply && status == 0) {
        gbinder_remote_reply_init_reader(reply, &reader);
        if (gbinder_reader_read_int32(&reader, &exception) && exception == 0)
            sensors = gbinder_reader_read_hidl_type_vec(&reader, struct sensor_info, &count);
    }

    guint32 types = 0;
    for (gsize i = 0; sensors && i < count; ++i) {
        if (sensors[i].type > 0 && sensors[i].type < 32)
            types |= 1u << sensors[i].type;
    }
    gbinder_remote_reply_unref(reply);
    gbinder_client_unref(client);
    gbinder_servicemanager_unref(manager);
    if (!types) {
        g_printerr("marble_sensors_hidl=blocked|reason=missing-sensor-list|status=%d|exception=%d\n",
            status, exception);
        return 1;
    }

    g_print("marble_sensors_hidl=ready|count=%zu|accelerometer=%u|magnetometer=%u"
        "|gyroscope=%u|light=%u|proximity=%u\n", count, (types >> 1) & 1u, (types >> 2) & 1u,
        (types >> 4) & 1u, (types >> 5) & 1u, (types >> 8) & 1u);
    return 0;
}
