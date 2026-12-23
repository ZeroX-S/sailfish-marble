#include <gbinder.h>
#include <string.h>

#define FACTORY "android.hardware.audio@7.0::IDevicesFactory"
#define DEVICE "android.hardware.audio@7.0::IDevice"

/* Android 12 Audio HAL 7.0 transaction order in IDevicesFactory.hal and IDevice.hal. */
enum { FACTORY_OPEN_DEVICE = 1 };
enum { DEVICE_INIT_CHECK = 1 };

static GBinderRemoteReply *call(GBinderClient *client, guint method,
    GBinderLocalRequest *request, GBinderReader *reader)
{
    int transport = -1;
    gint32 exception = -1;
    gint32 result = -1;
    GBinderRemoteReply *reply = gbinder_client_transact_sync_reply(client, method,
        request, &transport);

    if (reply && transport == 0) {
        gbinder_remote_reply_init_reader(reply, reader);
        if (gbinder_reader_read_int32(reader, &exception) && exception == 0 &&
            gbinder_reader_read_int32(reader, &result) && result == 0)
            return reply;
    }

    g_printerr("marble_audio_hidl=blocked|method=%u|transport=%d|exception=%d|result=%d\n",
        method, transport, exception, result);
    gbinder_remote_reply_unref(reply);
    return NULL;
}

static gboolean check_device(GBinderClient *factory, const char *name)
{
    GBinderReader reader;
    GBinderLocalRequest *request = gbinder_client_new_request(factory);
    gbinder_local_request_append_hidl_string(request, name);
    g_printerr("marble_audio_hidl=calling|method=openDevice|device=%s\n", name);
    GBinderRemoteReply *reply = call(factory, FACTORY_OPEN_DEVICE, request, &reader);
    gbinder_local_request_unref(request);
    if (!reply)
        return FALSE;

    GBinderRemoteObject *object = gbinder_reader_read_object(&reader);
    gbinder_remote_reply_unref(reply);
    if (!object) {
        g_printerr("marble_audio_hidl=blocked|reason=missing-device|device=%s\n", name);
        return FALSE;
    }

    GBinderClient *device = gbinder_client_new(object, DEVICE);
    gbinder_remote_object_unref(object);
    g_printerr("marble_audio_hidl=calling|method=initCheck|device=%s\n", name);
    reply = call(device, DEVICE_INIT_CHECK, NULL, &reader);
    gboolean ready = reply != NULL;
    gbinder_remote_reply_unref(reply);
    gbinder_client_unref(device);
    return ready;
}

int main(int argc, char **argv)
{
    const char *device_name = "primary";
    if (argc == 2 && strcmp(argv[1], "--usb") == 0)
        device_name = "usb";
    else if (argc != 1)
        return 2;

    GBinderServiceManager *manager = gbinder_servicemanager_new("/dev/hwbinder");
    if (!manager)
        return 1;

    int status = -1;
    g_printerr("marble_audio_hidl=calling|method=getService|interface=%s\n", FACTORY);
    GBinderRemoteObject *object = gbinder_servicemanager_get_service_sync(manager,
        FACTORY "/default", &status);
    if (!object || status) {
        g_printerr("marble_audio_hidl=blocked|reason=missing-factory|status=%d\n", status);
        gbinder_servicemanager_unref(manager);
        return 1;
    }

    GBinderClient *factory = gbinder_client_new(object, FACTORY);
    gboolean ready = check_device(factory, device_name);
    gbinder_client_unref(factory);
    gbinder_servicemanager_unref(manager);
    if (ready)
        g_print("marble_audio_hidl=ready|interface=%s|device=%s|init_check=ok\n", FACTORY, device_name);
    return ready ? 0 : 1;
}
