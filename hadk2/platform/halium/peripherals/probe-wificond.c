/* Exercise the Android 12.1 wifinl80211 Binder service on the real STA interface. */
#include <gbinder.h>

#define COND "android.net.wifi.nl80211.IWificond"
#define CLIENT "android.net.wifi.nl80211.IClientInterface"
#define SCANNER "android.net.wifi.nl80211.IWifiScannerImpl"
#define EVENT "android.net.wifi.nl80211.IScanEvent"

enum { CREATE_CLIENT = 2, REMOVE_CLIENT = 4, GET_SCANNER = 5 };
enum { GET_SCAN_RESULTS = 1, SCAN = 3, SUBSCRIBE = 4, UNSUBSCRIBE = 5 };

struct scan_context {
    GMainLoop *loop;
    gboolean complete;
    gboolean success;
};

static GBinderRemoteReply *call(GBinderClient *client, guint code,
    GBinderLocalRequest *request, GBinderReader *reader)
{
    int transport = -1;
    gint32 exception = -1;
    GBinderRemoteReply *reply = gbinder_client_transact_sync_reply(client, code, request, &transport);
    gbinder_local_request_unref(request);
    if (reply && transport == 0) {
        gbinder_remote_reply_init_reader(reply, reader);
        if (gbinder_reader_read_int32(reader, &exception) && exception == 0)
            return reply;
    }
    g_printerr("marble_wificond_transaction=blocked|code=%u|transport=%d|exception=%d\n",
               code, transport, exception);
    gbinder_remote_reply_unref(reply);
    return NULL;
}

static GBinderRemoteObject *get_object(GBinderClient *client, guint code, GBinderLocalRequest *request)
{
    GBinderReader reader;
    GBinderRemoteReply *reply = call(client, code, request, &reader);
    GBinderRemoteObject *object = reply ? gbinder_reader_read_object(&reader) : NULL;
    gbinder_remote_reply_unref(reply);
    return object;
}

static GBinderLocalReply *scan_event(GBinderLocalObject *object, GBinderRemoteRequest *req,
    guint code, guint flags, int *status, void *data)
{
    (void)object;
    struct scan_context *scan = data;
    if (g_strcmp0(gbinder_remote_request_interface(req), EVENT) ||
        !(flags & GBINDER_TX_FLAG_ONEWAY) || (code != 1 && code != 2)) {
        *status = GBINDER_STATUS_FAILED;
        return NULL;
    }
    scan->complete = TRUE;
    scan->success = code == 1;
    *status = GBINDER_STATUS_OK;
    g_main_loop_quit(scan->loop);
    return NULL;
}

static gboolean finish_waiting(gpointer data)
{
    g_main_loop_quit(data);
    return G_SOURCE_CONTINUE;
}

static gboolean scan_once(GBinderServiceManager *manager, GBinderClient *scanner)
{
    struct scan_context scan = { .loop = g_main_loop_new(NULL, FALSE) };
    GBinderLocalObject *callback = gbinder_servicemanager_new_local_object(manager, EVENT,
                                                                          scan_event, &scan);
    GBinderLocalRequest *request = gbinder_client_new_request(scanner);
    gbinder_local_request_append_local_object(request, callback);
    gboolean subscribed = gbinder_client_transact_sync_oneway(scanner, SUBSCRIBE, request) == 0;
    gbinder_local_request_unref(request);

    GBinderReader reader;
    GBinderRemoteReply *reply = NULL;
    gint32 accepted = 0;
    if (subscribed) {
        request = gbinder_client_new_request(scanner);
        /* Present object, low-span mode, RNR off, all allowed channels, no hidden SSIDs. */
        gbinder_local_request_append_int32(request, 1);
        for (unsigned i = 0; i < 4; i++)
            gbinder_local_request_append_int32(request, 0);
        reply = call(scanner, SCAN, request, &reader);
        if (reply)
            gbinder_reader_read_int32(&reader, &accepted);
        gbinder_remote_reply_unref(reply);
    }
    if (accepted && !scan.complete) {
        guint timeout = g_timeout_add_seconds(12, finish_waiting, scan.loop);
        g_main_loop_run(scan.loop);
        g_source_remove(timeout);
    }
    gint32 count = -1;
    if (scan.success) {
        reply = call(scanner, GET_SCAN_RESULTS, NULL, &reader);
        if (reply)
            gbinder_reader_read_int32(&reader, &count);
        gbinder_remote_reply_unref(reply);
    }
    if (subscribed)
        gbinder_client_transact_sync_oneway(scanner, UNSUBSCRIBE, NULL);
    gbinder_local_object_drop(callback);
    g_main_loop_unref(scan.loop);
    gboolean ok = accepted && scan.complete && scan.success && count > 0;
    g_print("marble_wificond_scan=%s|accepted=%d|event=%s|bss_count=%d\n", ok ? "ready" : "blocked",
            accepted, scan.complete ? (scan.success ? "ready" : "failed") : "missing", count);
    return ok;
}

int main(void)
{
    GBinderServiceManager *manager = gbinder_servicemanager_new("/dev/binder");
    if (!manager)
        return 1;
    int status = -1;
    GBinderRemoteObject *object = gbinder_servicemanager_get_service_sync(manager, "wifinl80211", &status);
    if (!object || status) {
        g_printerr("marble_wificond=blocked|reason=missing-service|status=%d\n", status);
        gbinder_servicemanager_unref(manager);
        return 1;
    }
    GBinderClient *cond = gbinder_client_new(object, COND);
    GBinderLocalRequest *request = gbinder_client_new_request(cond);
    gbinder_local_request_append_string16(request, "wlan0");
    object = get_object(cond, CREATE_CLIENT, request);
    gboolean created = object != NULL;
    gboolean ok = FALSE;
    if (created) {
        GBinderClient *client = gbinder_client_new(object, CLIENT);
        gbinder_remote_object_unref(object);
        object = get_object(client, GET_SCANNER, NULL);
        if (object) {
            GBinderClient *scanner = gbinder_client_new(object, SCANNER);
            gbinder_remote_object_unref(object);
            ok = scan_once(manager, scanner);
            gbinder_client_unref(scanner);
        }
        gbinder_client_unref(client);
        request = gbinder_client_new_request(cond);
        gbinder_local_request_append_string16(request, "wlan0");
        GBinderReader reader;
        GBinderRemoteReply *reply = call(cond, REMOVE_CLIENT, request, &reader);
        gbinder_remote_reply_unref(reply);
    }
    gbinder_client_unref(cond);
    gbinder_servicemanager_unref(manager);
    return ok ? 0 : 1;
}
