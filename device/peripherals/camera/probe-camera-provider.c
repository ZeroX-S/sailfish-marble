#include <errno.h>
#include <gbinder.h>
#include <stdbool.h>
#include <stdio.h>
#include <string.h>

#define PROVIDER "android.hardware.camera.provider@2.7::ICameraProvider"
#define PROVIDER_BASE "android.hardware.camera.provider@2.4::ICameraProvider"
#define CALLBACK "android.hardware.camera.provider@2.4::ICameraProviderCallback"
#define CAMERA_DEVICE "android.hardware.camera.device@3.2::ICameraDevice"

enum { CAMERA_SET_CALLBACK = 1, CAMERA_GET_IDS = 3, CAMERA_GET_DEVICE = 6 };
enum { CAMERA_GET_CHARACTERISTICS = 2 };

struct probe {
    GMainLoop *loop;
    gulong ongoing;
    unsigned count;
    unsigned characteristics;
    gboolean completed;
};

static gboolean timed_out(void *arg)
{
    struct probe *probe = arg;
    fputs("marble_camera_ids=blocked|reason=binder-timeout\n", stderr);
    g_main_loop_quit(probe->loop);
    return G_SOURCE_CONTINUE;
}

static gboolean read_status(GBinderReader *reader, GBinderRemoteReply *reply,
    int binder_status, const char *operation)
{
    gint32 hidl = -1, hal = -1;
    if (reply && binder_status == 0) {
        gbinder_remote_reply_init_reader(reply, reader);
        if (gbinder_reader_read_int32(reader, &hidl) && hidl == 0 &&
            gbinder_reader_read_int32(reader, &hal) && hal == 0)
            return TRUE;
    }
    fprintf(stderr, "marble_camera_operation=blocked|name=%s|binder=%d|hidl=%d|hal=%d\n",
        operation, binder_status, hidl, hal);
    return FALSE;
}

static bool get_characteristics(GBinderClient *provider, const char *id)
{
    GBinderLocalRequest *request = gbinder_client_new_request(provider);
    gbinder_local_request_append_hidl_string(request, id);
    int status = -1;
    GBinderRemoteReply *reply = gbinder_client_transact_sync_reply(provider, CAMERA_GET_DEVICE, request, &status);
    gbinder_local_request_unref(request);
    GBinderReader reader;
    GBinderRemoteObject *device = read_status(&reader, reply, status, "getCameraDeviceInterface_V3_x")
        ? gbinder_reader_read_object(&reader) : NULL;
    if (!device) {
        gbinder_remote_reply_unref(reply);
        return false;
    }
    GBinderClient *client = gbinder_client_new(device, CAMERA_DEVICE);
    gbinder_remote_object_unref(device);
    gbinder_remote_reply_unref(reply);

    reply = gbinder_client_transact_sync_reply(client, CAMERA_GET_CHARACTERISTICS, NULL, &status);
    bool valid = false;
    if (read_status(&reader, reply, status, "getCameraCharacteristics")) {
        gsize size;
        const guint8 *metadata = gbinder_reader_read_hidl_byte_vec(&reader, &size);
        /* Android's camera_metadata_t starts with size, version, flags and entry count. */
        guint32 header[4];
        if (metadata && size >= sizeof(header)) {
            memcpy(header, metadata, sizeof(header));
            valid = header[0] == size && header[1] == 1 && header[3] > 0;
            if (valid) printf("marble_camera_metadata=ready|id=%s|bytes=%zu|entries=%u\n", id, size, header[3]);
        }
    }
    gbinder_remote_reply_unref(reply);
    gbinder_client_unref(client);
    return valid;
}

static void ids_reply(GBinderClient *client, GBinderRemoteReply *reply, int status, void *arg)
{
    struct probe *probe = arg;
    probe->ongoing = 0;
    GBinderReader reader;
    if (read_status(&reader, reply, status, "getCameraIdList")) {
        char **devices = gbinder_reader_read_hidl_string_vec(&reader);
        probe->count = devices ? g_strv_length(devices) : 0;
        printf("marble_camera_ids=%s|count=%u\n", probe->count ? "ready" : "blocked", probe->count);
        for (unsigned i = 0; i < probe->count; ++i) {
            printf("marble_camera_id=%s\n", devices[i]);
            if (get_characteristics(client, devices[i])) ++probe->characteristics;
        }
        g_strfreev(devices);
        probe->completed = TRUE;
    }
    g_main_loop_quit(probe->loop);
}

static void callback_reply(GBinderClient *client, GBinderRemoteReply *reply, int status, void *arg)
{
    struct probe *probe = arg;
    probe->ongoing = 0;
    GBinderReader reader;
    if (read_status(&reader, reply, status, "setCallback")) {
        puts("marble_camera_callback=registered");
        probe->ongoing = gbinder_client_transact(client, CAMERA_GET_IDS, 0, NULL, ids_reply, NULL, probe);
    }
    if (!probe->ongoing) g_main_loop_quit(probe->loop);
}

static GBinderLocalReply *provider_event(GBinderLocalObject *object, GBinderRemoteRequest *request,
    guint code, guint flags, int *status, void *arg)
{
    (void)flags;
    (void)arg;
    if (g_strcmp0(gbinder_remote_request_interface(request), CALLBACK) != 0 || (code != 1 && code != 2)) {
        *status = -EBADMSG;
        return NULL;
    }
    GBinderReader reader;
    gint32 value;
    gbinder_remote_request_init_reader(request, &reader);
    const char *id = gbinder_reader_read_hidl_string_c(&reader);
    if (!id || !gbinder_reader_read_int32(&reader, &value)) {
        *status = -EBADMSG;
        return NULL;
    }
    printf("marble_camera_event=%s|device=%s|status=%d\n", code == 1 ? "device" : "torch", id, value);
    *status = 0;
    return gbinder_local_reply_append_int32(gbinder_local_object_new_reply(object), 0);
}

int main(int argc, char **argv)
{
    if (argc != 2) return 2;
    int status = -1;
    GBinderServiceManager *manager = gbinder_servicemanager_new2(argv[1], "hidl", "hidl");
    GBinderRemoteObject *service = gbinder_servicemanager_get_service_sync(manager, PROVIDER "/legacy/1", &status);
    struct probe probe = {0};
    if (service) {
        GBinderClient *client = gbinder_client_new(service, PROVIDER_BASE);
        GBinderLocalObject *callback = gbinder_servicemanager_new_local_object(manager, CALLBACK, provider_event, NULL);
        GBinderLocalRequest *request = gbinder_client_new_request(client);
        probe.loop = g_main_loop_new(NULL, FALSE);
        if (callback && request) {
            gbinder_local_request_append_local_object(request, callback);
            probe.ongoing = gbinder_client_transact(client, CAMERA_SET_CALLBACK, 0, request,
                callback_reply, NULL, &probe);
            if (probe.ongoing) {
                guint timer = g_timeout_add_seconds(7, timed_out, &probe);
                g_main_loop_run(probe.loop);
                g_source_remove(timer);
                if (probe.ongoing) gbinder_client_cancel(client, probe.ongoing);
            }
        }
        gbinder_local_request_unref(request);
        gbinder_local_object_drop(callback);
        gbinder_client_unref(client);
        g_main_loop_unref(probe.loop);
    } else {
        fprintf(stderr, "marble_camera_provider=blocked|binder=%d\n", status);
    }
    gbinder_servicemanager_unref(manager);
    return !probe.completed || probe.count == 0 || probe.characteristics != probe.count;
}
