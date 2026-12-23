#include <gbinder.h>

#define NFC "android.hardware.nfc@1.0::INfc"
#define NFC_CALLBACK "android.hardware.nfc@1.0::INfcClientCallback"

enum { NFC_OPEN = 1, NFC_WRITE = 2, NFC_CLOSE = 5 };
enum { NFC_SEND_EVENT = 1, NFC_SEND_DATA = 2 };
enum { NFC_OPEN_COMPLETE = 0, NFC_CLOSE_COMPLETE = 1, NFC_ERROR = 6 };
enum { NEED_ACK = 1, NEED_EVENT = 2, NEED_RESPONSE = 4, NEED_NOTIFICATION = 8 };

struct probe {
    GMainLoop *loop;
    guint timeout;
    guint need;
    guint received;
    gint32 expected_event;
    gint32 expected_reply;
    guint8 header;
    guint8 opcode;
    gboolean failed;
};

static void check_complete(struct probe *probe)
{
    if (probe->failed || (probe->received & probe->need) == probe->need)
        g_main_loop_quit(probe->loop);
}

static gboolean timed_out(gpointer data)
{
    struct probe *probe = data;
    probe->timeout = 0;
    probe->failed = TRUE;
    check_complete(probe);
    return G_SOURCE_REMOVE;
}

static void transaction_done(GBinderClient *client, GBinderRemoteReply *reply,
    int transport, void *data)
{
    struct probe *probe = data;
    GBinderReader reader;
    gint32 exception = -1;
    gint32 result = -1;

    (void)client;
    if (reply) {
        gbinder_remote_reply_init_reader(reply, &reader);
        if (gbinder_reader_read_int32(&reader, &exception) && exception == 0)
            gbinder_reader_read_int32(&reader, &result);
    }
    g_print("marble_nfc_hidl_reply|transport=%d|exception=%d|result=%d\n",
        transport, exception, result);
    probe->received |= NEED_ACK;
    if (transport || exception ||
            (probe->expected_reply < 0 ? result <= 0 : result != probe->expected_reply))
        probe->failed = TRUE;
    check_complete(probe);
}

static GBinderLocalReply *nfc_callback(GBinderLocalObject *object,
    GBinderRemoteRequest *request, guint method, guint flags, int *status, void *data)
{
    struct probe *probe = data;
    GBinderReader reader;

    *status = GBINDER_STATUS_FAILED;
    if ((flags & GBINDER_TX_FLAG_ONEWAY) ||
            g_strcmp0(gbinder_remote_request_interface(request), NFC_CALLBACK))
        return NULL;
    gbinder_remote_request_init_reader(request, &reader);

    if (method == NFC_SEND_EVENT) {
        gint32 event, result;
        if (!gbinder_reader_read_int32(&reader, &event) ||
                !gbinder_reader_read_int32(&reader, &result))
            return NULL;
        g_print("marble_nfc_hidl_event|event=%d|status=%d\n", event, result);
        if (event == NFC_ERROR || (event == probe->expected_event && result))
            probe->failed = TRUE;
        else if (event == probe->expected_event)
            probe->received |= NEED_EVENT;
    } else if (method == NFC_SEND_DATA) {
        gsize count = 0;
        const guint8 *packet = gbinder_reader_read_hidl_byte_vec(&reader, &count);
        if (!packet || count < 3 || count != (gsize)packet[2] + 3)
            return NULL;
        g_print("marble_nfc_hidl_packet|header=%02x:%02x|bytes=%zu\n",
            packet[0], packet[1], (size_t)count);
        if ((probe->need & NEED_RESPONSE) && packet[1] == probe->opcode) {
            if (packet[0] == probe->header && count >= 4) {
                g_print("marble_nfc_hidl_status|header=%02x:%02x|status=%u\n",
                    packet[0], packet[1], packet[3]);
                if (packet[3])
                    probe->failed = TRUE;
                else
                    probe->received |= NEED_RESPONSE;
            } else if (packet[0] == 0x60 && (probe->need & NEED_NOTIFICATION) &&
                     count >= 10 && packet[5] >> 4 == 2)
                probe->received |= NEED_NOTIFICATION;
        }
    } else {
        return NULL;
    }
    check_complete(probe);
    *status = GBINDER_STATUS_OK;
    return gbinder_local_reply_append_int32(gbinder_local_object_new_reply(object), 0);
}

static gboolean exchange(GBinderClient *client, struct probe *probe, guint method,
    GBinderLocalRequest *request, guint need, gint32 expected)
{
    probe->need = NEED_ACK | need;
    probe->received = 0;
    probe->failed = FALSE;
    probe->expected_reply = expected;
    gulong transaction = gbinder_client_transact(client, method, 0, request,
        transaction_done, NULL, probe);
    if (!transaction)
        return FALSE;

    probe->timeout = g_timeout_add_seconds(9, timed_out, probe);
    g_main_loop_run(probe->loop);
    if (probe->timeout)
        g_source_remove(probe->timeout);
    if (!(probe->received & NEED_ACK))
        gbinder_client_cancel(client, transaction);
    return !probe->failed;
}

static gboolean command(GBinderClient *client, struct probe *probe,
    const guint8 *bytes, gsize count, guint need)
{
    GBinderLocalRequest *request = gbinder_client_new_request(client);
    GBinderWriter writer;
    gbinder_local_request_init_writer(request, &writer);
    gbinder_writer_append_hidl_vec(&writer, bytes, count, 1);
    probe->header = bytes[0] + 0x20;
    probe->opcode = bytes[1];
    probe->expected_event = -1;
    /* The HAL can rewrite outgoing packets and returns the resulting length. */
    gboolean ok = exchange(client, probe, NFC_WRITE, request, need, -1);
    gbinder_local_request_unref(request);
    return ok;
}

int main(void)
{
    static const guint8 reset[] = { 0x20, 0x00, 0x01, 0x00 };
    static const guint8 init[] = { 0x20, 0x01, 0x02, 0x00, 0x00 };
    static const guint8 screen_on[] = { 0x20, 0x09, 0x01, 0x00 };
    static const guint8 map_type2[] = { 0x21, 0x00, 0x04, 0x01, 0x02, 0x01, 0x01 };
    static const guint8 poll_a[] = { 0x21, 0x03, 0x03, 0x01, 0x00, 0x01 };
    static const guint8 deactivate[] = { 0x21, 0x06, 0x01, 0x00 };
    GBinderServiceManager *manager = gbinder_servicemanager_new("/dev/hwbinder");
    if (!manager)
        return 1;

    int status = -1;
    GBinderRemoteObject *remote = gbinder_servicemanager_get_service_sync(manager, NFC "/default", &status);
    if (!remote || status) {
        g_printerr("original NFC HAL unavailable, Binder status=%d\n", status);
        gbinder_servicemanager_unref(manager);
        return 1;
    }
    GBinderClient *client = gbinder_client_new(remote, NFC);
    struct probe probe = { .loop = g_main_loop_new(NULL, FALSE), .expected_event = NFC_OPEN_COMPLETE };
    GBinderLocalObject *callbacks = gbinder_servicemanager_new_local_object(manager,
        NFC_CALLBACK, nfc_callback, &probe);
    GBinderLocalRequest *request = gbinder_client_new_request(client);
    gbinder_local_request_append_local_object(request, callbacks);
    gboolean opened = exchange(client, &probe, NFC_OPEN, request, NEED_EVENT, 0);
    gbinder_local_request_unref(request);

    gboolean initialized = opened && command(client, &probe, reset, sizeof(reset),
        NEED_RESPONSE | NEED_NOTIFICATION) && command(client, &probe, init, sizeof(init), NEED_RESPONSE);
    gboolean discovery = initialized && command(client, &probe, screen_on, sizeof(screen_on), NEED_RESPONSE) &&
        command(client, &probe, map_type2, sizeof(map_type2), NEED_RESPONSE) &&
        command(client, &probe, poll_a, sizeof(poll_a), NEED_RESPONSE) &&
        command(client, &probe, deactivate, sizeof(deactivate), NEED_RESPONSE);
    probe.expected_event = NFC_CLOSE_COMPLETE;
    gboolean closed = exchange(client, &probe, NFC_CLOSE, NULL, NEED_EVENT, 0);
    gbinder_local_object_drop(callbacks);
    gbinder_client_unref(client);
    g_main_loop_unref(probe.loop);
    gbinder_servicemanager_unref(manager);

    if (discovery && closed) {
        g_print("marble_nfc_hidl=ready|interface=%s|reset=nci2|core_init=ok"
            "|nfc_a=discover-and-deactivate|close=ok\n", NFC);
        return 0;
    }
    g_printerr("marble_nfc_hidl=blocked|opened=%d|initialized=%d|discovery=%d|closed=%d\n",
        opened, initialized, discovery, closed);
    return 1;
}
