// SPDX-License-Identifier: GPL-2.0-only
#include <gbinder.h>
#include <glib.h>
#include <radio_types.h>

static const char *const response_ifaces[] = {
    "android.hardware.radio@1.6::IRadioResponse",
    "android.hardware.radio@1.5::IRadioResponse",
    "android.hardware.radio@1.4::IRadioResponse",
    "android.hardware.radio@1.3::IRadioResponse",
    "android.hardware.radio@1.2::IRadioResponse",
    "android.hardware.radio@1.1::IRadioResponse",
    "android.hardware.radio@1.0::IRadioResponse",
    NULL,
};

static const char *const indication_ifaces[] = {
    "android.hardware.radio@1.6::IRadioIndication",
    "android.hardware.radio@1.5::IRadioIndication",
    "android.hardware.radio@1.4::IRadioIndication",
    "android.hardware.radio@1.3::IRadioIndication",
    "android.hardware.radio@1.2::IRadioIndication",
    "android.hardware.radio@1.1::IRadioIndication",
    "android.hardware.radio@1.0::IRadioIndication",
    NULL,
};

struct observation {
    GMainLoop *loop;
    gboolean died;
    gboolean connected;
};

static GBinderLocalReply *indication(GBinderLocalObject *object,
    GBinderRemoteRequest *request, guint code, guint flags, int *status, void *data)
{
    struct observation *observation = data;
    (void)object;
    (void)request;
    if ((flags & GBINDER_TX_FLAG_ONEWAY) && code == RADIO_IND_RIL_CONNECTED)
        observation->connected = TRUE;
    *status = flags & GBINDER_TX_FLAG_ONEWAY ? GBINDER_STATUS_OK : GBINDER_STATUS_FAILED;
    return NULL;
}

static GBinderLocalReply *response(GBinderLocalObject *object,
    GBinderRemoteRequest *request, guint code, guint flags, int *status, void *data)
{
    (void)object;
    (void)request;
    (void)code;
    (void)data;
    *status = flags & GBINDER_TX_FLAG_ONEWAY ? GBINDER_STATUS_OK : GBINDER_STATUS_FAILED;
    return NULL;
}

static void died(GBinderRemoteObject *object, void *data)
{
    struct observation *observation = data;
    (void)object;
    observation->died = TRUE;
    g_main_loop_quit(observation->loop);
}

static gboolean expired(void *data)
{
    struct observation *observation = data;
    g_main_loop_quit(observation->loop);
    return G_SOURCE_REMOVE;
}

int main(int argc, char **argv)
{
    if (argc != 2 || !g_str_equal(argv[1], "1.6"))
        return 2;
    GBinderServiceManager *manager = gbinder_servicemanager_new("/dev/hwbinder");
    if (!manager)
        return 1;
    GBinderRemoteObject *radio = gbinder_servicemanager_get_service_sync(
        manager, "android.hardware.radio@1.6::IRadio/slot1", NULL);
    if (!radio) {
        gbinder_servicemanager_unref(manager);
        return 1;
    }
    gbinder_remote_object_ref(radio);
    struct observation observation = { .loop = g_main_loop_new(NULL, FALSE) };
    GBinderLocalObject *reply_object = gbinder_servicemanager_new_local_object2(
        manager, response_ifaces, response, &observation);
    GBinderLocalObject *indication_object = gbinder_servicemanager_new_local_object2(
        manager, indication_ifaces, indication, &observation);
    gbinder_local_object_set_stability(reply_object, GBINDER_STABILITY_SYSTEM);
    gbinder_local_object_set_stability(indication_object, GBINDER_STABILITY_SYSTEM);
    gulong handler = gbinder_remote_object_add_death_handler(radio, died, &observation);
    GBinderClient *client = gbinder_client_new(radio, "android.hardware.radio@1.0::IRadio");
    GBinderLocalRequest *request = gbinder_client_new_request(client);
    GBinderWriter writer;
    int transport = GBINDER_STATUS_FAILED;
    gbinder_local_request_init_writer(request, &writer);
    gbinder_writer_append_local_object(&writer, reply_object);
    gbinder_writer_append_local_object(&writer, indication_object);
    GBinderRemoteReply *reply = gbinder_client_transact_sync_reply(
        client, RADIO_REQ_SET_RESPONSE_FUNCTIONS, request, &transport);
    gint32 status = -1;
    if (reply) {
        GBinderReader reader;
        gbinder_remote_reply_init_reader(reply, &reader);
        gbinder_reader_read_int32(&reader, &status);
    }
    gbinder_remote_reply_unref(reply);
    gbinder_local_request_unref(request);
    g_print("marble_radio_client=observing|slot=1|transport=hidl-1.6|status=%d|binder=%d\n",
            status, transport);

    if (transport == GBINDER_STATUS_OK && status == 0 &&
        !gbinder_remote_object_is_dead(radio)) {
        guint timer = g_timeout_add_seconds(22, expired, &observation);
        g_main_loop_run(observation.loop);
        if (observation.died)
            g_source_remove(timer);
    }
    const gboolean alive = transport == GBINDER_STATUS_OK && status == 0 &&
        !observation.died && !gbinder_remote_object_is_dead(radio);
    g_print("marble_radio_client=%s|slot=1|callback_attempted=1|ril_connected=%d\n",
            alive ? "ready" : "blocked", observation.connected);
    gbinder_client_unref(client);
    gbinder_remote_object_remove_handler(radio, handler);
    gbinder_remote_object_unref(radio);
    gbinder_local_object_unref(reply_object);
    gbinder_local_object_unref(indication_object);
    g_main_loop_unref(observation.loop);
    gbinder_servicemanager_unref(manager);
    return alive ? 0 : 1;
}
