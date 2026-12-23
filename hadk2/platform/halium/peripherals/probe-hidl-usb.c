#include <gbinder.h>
#include <string.h>

#define USB_INTERFACE "android.hardware.usb@1.0::IUsb"
#define USB_INSTANCE "android.hardware.usb@1.2::IUsb/default"
#define USB_CALLBACK "android.hardware.usb@1.0::IUsbCallback"

enum { USB_SET_CALLBACK = 2, USB_QUERY_PORT_STATUS = 3 };
enum { USB_NOTIFY_PORT_STATUS = 1 };

struct port_status {
    GBinderHidlString name;
    guint32 data_role;
    guint32 power_role;
    guint32 mode;
    guint8 can_change_mode;
    guint8 can_change_data_role;
    guint8 can_change_power_role;
    guint32 supported_modes;
};

struct observation {
    GMainLoop *loop;
    gboolean verified;
};

G_STATIC_ASSERT(sizeof(struct port_status) == 40);

static GBinderLocalReply *observe(GBinderLocalObject *object, GBinderRemoteRequest *request,
    guint code, guint flags, int *transport, void *data)
{
    (void)object;
    struct observation *observation = data;
    const char *iface = gbinder_remote_request_interface(request);
    if (!(flags & GBINDER_TX_FLAG_ONEWAY) || code != USB_NOTIFY_PORT_STATUS ||
            g_strcmp0(iface, USB_CALLBACK)) {
        *transport = GBINDER_STATUS_FAILED;
        return NULL;
    }

    GBinderReader reader;
    gbinder_remote_request_init_reader(request, &reader);
    gsize count = 0;
    const struct port_status *ports = gbinder_reader_read_hidl_type_vec(
        &reader, struct port_status, &count);
    gboolean decoded = ports && count <= 16;
    gboolean port0 = FALSE;
    for (gsize index = 0; decoded && index < count; index++) {
        GBinderBuffer *name = gbinder_reader_read_buffer(&reader);
        decoded = name && name->data == ports[index].name.data.str &&
            name->size == ports[index].name.len + 1 && name->size > 1 &&
            ((const char *)name->data)[name->size - 1] == '\0';
        if (decoded && name->size == sizeof("port0") && !memcmp(name->data, "port0", name->size)) {
            g_print("marble_usb_hidl_port|name=port0|data_role=%u|power_role=%u|mode=%u\n",
                    ports[index].data_role, ports[index].power_role, ports[index].mode);
            port0 = ports[index].data_role == 2 && ports[index].power_role == 2;
        }
        gbinder_buffer_free(name);
    }

    guint32 status = G_MAXUINT32;
    if (decoded)
        decoded = gbinder_reader_read_uint32(&reader, &status);
    g_print("marble_usb_hidl_callback|status=%u|ports=%zu|decoded=%s\n",
            status, (size_t)count, decoded ? "yes" : "no");
    observation->verified = decoded && status == 0 && port0;
    *transport = GBINDER_STATUS_OK;
    g_main_loop_quit(observation->loop);
    return NULL;
}

static gboolean stop_waiting(gpointer data)
{
    g_main_loop_quit(data);
    return G_SOURCE_CONTINUE;
}

static int set_callback(GBinderClient *client, GBinderLocalObject *callback)
{
    GBinderLocalRequest *request = gbinder_client_new_request(client);
    gbinder_local_request_append_local_object(request, callback);
    int result = gbinder_client_transact_sync_oneway(client, USB_SET_CALLBACK, request);
    gbinder_local_request_unref(request);
    return result;
}

int main(void)
{
    int status = -1;
    GBinderServiceManager *manager = gbinder_servicemanager_new("/dev/hwbinder");
    if (!manager)
        return 1;
    GBinderRemoteObject *remote = gbinder_servicemanager_get_service_sync(manager, USB_INSTANCE, &status);
    if (!remote || status) {
        g_printerr("marble_usb_hidl=blocked|reason=missing-manager-endpoint|status=%d\n", status);
        gbinder_servicemanager_unref(manager);
        return 1;
    }

    struct observation observation = { .loop = g_main_loop_new(NULL, FALSE) };
    GBinderClient *client = gbinder_client_new(remote, USB_INTERFACE);
    GBinderLocalObject *callback = gbinder_servicemanager_new_local_object(manager, USB_CALLBACK,
                                                                          observe, &observation);
    if (set_callback(client, callback) == 0) {
        status = gbinder_client_transact_sync_oneway(client, USB_QUERY_PORT_STATUS, NULL);
        if (status == 0) {
            guint timeout = g_timeout_add_seconds(8, stop_waiting, observation.loop);
            g_main_loop_run(observation.loop);
            g_source_remove(timeout);
        }
        set_callback(client, NULL);
    }
    gbinder_local_object_drop(callback);
    gbinder_client_unref(client);
    gbinder_servicemanager_unref(manager);
    g_main_loop_unref(observation.loop);
    if (observation.verified)
        g_print("marble_usb_hidl=ready|scope=physical-port-status|role=device-sink\n");
    return observation.verified ? 0 : 1;
}
