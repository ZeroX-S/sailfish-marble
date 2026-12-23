#include <errno.h>
#include <gbinder.h>
#include <stdint.h>
#include <stdio.h>

#define HCI_IFACE "android.hardware.bluetooth@1.0::IBluetoothHci"
#define CALLBACK_IFACE "android.hardware.bluetooth@1.0::IBluetoothHciCallbacks"

enum hci_transactions { HCI_INITIALIZE = 1, HCI_SEND_COMMAND = 2, HCI_CLOSE = 5 };
enum hci_callbacks { HCI_INITIALIZATION_COMPLETE = 1, HCI_EVENT_RECEIVED = 2 };

struct state {
    GMainLoop *loop;
    GBinderClient *client;
    gulong pending;
    guint command_source;
    gboolean init_acknowledged;
    gboolean initialized;
    gboolean confirmed;
};

static gboolean send_read_local_version(void *data);

static void queue_read_local_version(struct state *state)
{
    if (state->initialized && state->init_acknowledged)
        state->command_source = g_idle_add(send_read_local_version, state);
}

static gboolean timed_out(void *data)
{
    struct state *state = data;
    fputs("marble_bluetooth_hci=blocked|reason=callback-timeout\n", stderr);
    g_main_loop_quit(state->loop);
    return G_SOURCE_CONTINUE;
}

static void transaction_reply(GBinderClient *client, GBinderRemoteReply *reply, int status, void *data)
{
    (void)client;
    struct state *state = data;
    state->pending = 0;
    gint32 result = -1;
    if (status != GBINDER_STATUS_OK || !gbinder_remote_reply_read_int32(reply, &result) || result) {
        fprintf(stderr, "marble_bluetooth_hci=blocked|binder_status=%d|hal_status=%d\n", status, result);
        g_main_loop_quit(state->loop);
    } else if (!state->init_acknowledged) {
        state->init_acknowledged = TRUE;
        queue_read_local_version(state);
    }
}

static gboolean send_read_local_version(void *data)
{
    static const uint8_t command[] = {0x01, 0x10, 0x00};
    struct state *state = data;
    state->command_source = 0;
    GBinderLocalRequest *request = gbinder_client_new_request(state->client);
    if (request) {
        GBinderWriter writer;
        gbinder_local_request_init_writer(request, &writer);
        gbinder_writer_append_hidl_vec(&writer, command, sizeof(command), 1);
        state->pending = gbinder_client_transact(state->client, HCI_SEND_COMMAND, 0, request,
            transaction_reply, NULL, state);
        gbinder_local_request_unref(request);
    }
    if (!state->pending) g_main_loop_quit(state->loop);
    return G_SOURCE_REMOVE;
}

static GBinderLocalReply *on_hci_callback(GBinderLocalObject *object, GBinderRemoteRequest *request,
    guint code, guint flags, int *status, void *data)
{
    struct state *state = data;
    if ((flags & GBINDER_TX_FLAG_ONEWAY) || g_strcmp0(gbinder_remote_request_interface(request), CALLBACK_IFACE)) {
        *status = -EBADMSG;
        return NULL;
    }

    if (code == HCI_INITIALIZATION_COMPLETE) {
        gint32 result = -1;
        gboolean read = gbinder_remote_request_read_int32(request, &result);
        g_print("marble_bluetooth_hci_initialization=%d\n", result);
        if (read && result == 0 && !state->initialized) {
            state->initialized = TRUE;
            queue_read_local_version(state);
        } else if (!read || result != 0) {
            g_main_loop_quit(state->loop);
        }
    } else if (code == HCI_EVENT_RECEIVED && state->initialized) {
        GBinderReader reader;
        gsize count = 0;
        gbinder_remote_request_init_reader(request, &reader);
        const uint8_t *event = gbinder_reader_read_hidl_byte_vec(&reader, &count);
        if (event && count == 14 && event[0] == 0x0e && event[1] == 12 &&
                event[3] == 0x01 && event[4] == 0x10 && event[5] == 0) {
            unsigned int manufacturer = event[10] | event[11] << 8;
            g_print("marble_bluetooth_hci=ready|opcode=0x1001|hci_version=%u|manufacturer=%u\n",
                event[6], manufacturer);
            state->confirmed = TRUE;
            g_main_loop_quit(state->loop);
        }
    }

    *status = GBINDER_STATUS_OK;
    return gbinder_local_reply_append_int32(gbinder_local_object_new_reply(object), 0);
}

int main(int argc, char **argv)
{
    if (argc != 2) return 2;
    int result = 1;
    int status = -1;
    struct state state = {0};
    GBinderServiceManager *manager = gbinder_servicemanager_new2(argv[1], "hidl", "hidl");
    GBinderRemoteObject *service = gbinder_servicemanager_get_service_sync(manager, HCI_IFACE "/default", &status);
    if (service) {
        state.loop = g_main_loop_new(NULL, FALSE);
        state.client = gbinder_client_new(service, HCI_IFACE);
        GBinderLocalObject *callbacks = gbinder_servicemanager_new_local_object(manager, CALLBACK_IFACE,
            on_hci_callback, &state);
        GBinderLocalRequest *request = gbinder_client_new_request(state.client);
        if (callbacks && request) {
            gbinder_local_request_append_local_object(request, callbacks);
            state.pending = gbinder_client_transact(state.client, HCI_INITIALIZE, 0, request,
                transaction_reply, NULL, &state);
            if (state.pending) {
                guint timer = g_timeout_add_seconds(12, timed_out, &state);
                g_main_loop_run(state.loop);
                g_source_remove(timer);
                if (state.command_source) g_source_remove(state.command_source);
                if (state.pending) gbinder_client_cancel(state.client, state.pending);
                GBinderRemoteReply *close_reply = gbinder_client_transact_sync_reply(state.client, HCI_CLOSE,
                    NULL, &status);
                g_print("marble_bluetooth_hci_close=%d\n", status);
                gbinder_remote_reply_unref(close_reply);
                result = !state.confirmed || status != GBINDER_STATUS_OK;
            }
        }
        gbinder_local_request_unref(request);
        gbinder_local_object_drop(callbacks);
        gbinder_client_unref(state.client);
        g_main_loop_unref(state.loop);
    } else {
        fprintf(stderr, "marble_bluetooth_hci=blocked|reason=service-unavailable|status=%d\n", status);
    }
    gbinder_servicemanager_unref(manager);
    return result;
}
