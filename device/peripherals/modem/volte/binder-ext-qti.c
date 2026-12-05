/* SPDX-License-Identifier: GPL-2.0-only */
#include "qti-ims-v7.h"

#include <errno.h>
#include <gbinder.h>
#include <ofono/plugin.h>
#include <radio_instance.h>
#include <binder_ext_call_impl.h>
#include <binder_ext_ims_impl.h>
#include <binder_ext_plugin_impl.h>
#include <binder_ext_slot_impl.h>

enum { IMS_STATE, CALLS_CHANGED, DISCONNECTED, SIGNAL_COUNT };
enum { MAX_CALLS = 32, MAX_SERVICES = 64, RECONNECT_SECS = 3, REQUEST_SECS = 25 };
#define REGISTRATION_QUERY G_MAXINT
#define SERVICE_QUERY (G_MAXINT - 1)

typedef struct qti_slot QtiSlot;
typedef struct {
    QtiSlot *slot;
    guint serial, response, timer;
    BinderExtImsResultFunc ims;
    BinderExtCallResultFunc call;
    GDestroyNotify destroy;
    gpointer data;
} Pending;

struct qti_slot {
    BinderExtSlot parent;
    GBinderServiceManager *manager;
    GBinderRemoteObject *remote;
    GBinderClient *client;
    GBinderLocalObject *responses, *indications;
    GHashTable *pending;
    GPtrArray *calls;
    char *instance;
    guint retry, serial;
    gulong death;
    gint32 registration;
    BINDER_EXT_IMS_STATE state;
    gboolean voice, stopping;
};

typedef BinderExtSlotClass QtiSlotClass;
typedef BinderExtPlugin QtiPlugin;
typedef BinderExtPluginClass QtiPluginClass;

static guint signals[SIGNAL_COUNT];
static void ims_interface_init(BinderExtImsInterface *iface);
static void call_interface_init(BinderExtCallInterface *iface);
static gboolean connect_slot(gpointer data);

G_DEFINE_TYPE_WITH_CODE(QtiSlot, qti_slot, BINDER_EXT_TYPE_SLOT,
    G_IMPLEMENT_INTERFACE(BINDER_EXT_TYPE_IMS, ims_interface_init)
    G_IMPLEMENT_INTERFACE(BINDER_EXT_TYPE_CALL, call_interface_init))
G_DEFINE_TYPE(QtiPlugin, qti_plugin, BINDER_EXT_TYPE_PLUGIN)

static void pending_free(gpointer data)
{
    Pending *request = data;
    if (request->timer)
        g_source_remove(request->timer);
    if (request->destroy)
        request->destroy(request->data);
    g_free(request);
}

static void complete_request(QtiSlot *slot, guint serial, guint response, gboolean ok)
{
    gpointer key = GUINT_TO_POINTER(serial);
    Pending *request = g_hash_table_lookup(slot->pending, key);
    if (!request || (response && request->response != response))
        return;

    g_object_ref(slot);
    g_hash_table_steal(slot->pending, key);
    if (request->ims)
        request->ims(BINDER_EXT_IMS(slot),
            ok ? BINDER_EXT_IMS_RESULT_OK : BINDER_EXT_IMS_RESULT_ERROR, request->data);
    if (request->call)
        request->call(BINDER_EXT_CALL(slot),
            ok ? BINDER_EXT_CALL_RESULT_OK : BINDER_EXT_CALL_RESULT_ERROR, request->data);
    pending_free(request);
    g_object_unref(slot);
}

static gboolean request_expired(gpointer data)
{
    Pending *request = data;
    request->timer = 0;
    complete_request(request->slot, request->serial, 0, FALSE);
    return G_SOURCE_REMOVE;
}

static void call_free(gpointer data)
{
    BinderExtCallInfo *call = data;
    g_free((char *)call->number);
    g_free((char *)call->name);
    g_free(call);
}

static gboolean has_call(const GPtrArray *calls, guint id)
{
    for (guint i = 0; i < calls->len; i++) {
        const BinderExtCallInfo *call = calls->pdata[i];
        if (id == call->call_id)
            return TRUE;
    }
    return FALSE;
}

static void replace_calls(QtiSlot *slot, GPtrArray *calls, guint reason)
{
    GPtrArray *previous = slot->calls;
    slot->calls = calls;
    for (guint i = 0; i < previous->len; i++) {
        const BinderExtCallInfo *call = previous->pdata[i];
        if (!has_call(calls, call->call_id))
            g_signal_emit(slot, signals[DISCONNECTED], 0, call->call_id, reason);
    }
    g_ptr_array_unref(previous);
    g_signal_emit(slot, signals[CALLS_CHANGED], 0);
}

static void update_ims_state(QtiSlot *slot)
{
    BINDER_EXT_IMS_STATE state = BINDER_EXT_IMS_STATE_UNKNOWN;
    switch (slot->registration) {
    case QTI_REGISTERED:
        /* This oFono ABI exposes static feature flags and a state signal. */
        state = slot->voice ? BINDER_EXT_IMS_STATE_REGISTERED :
            BINDER_EXT_IMS_STATE_NOT_REGISTERED;
        break;
    case QTI_NOT_REGISTERED:
        state = BINDER_EXT_IMS_STATE_NOT_REGISTERED;
        break;
    case QTI_REGISTERING:
        state = BINDER_EXT_IMS_STATE_REGISTERING;
        break;
    }
    if (slot->state != state) {
        slot->state = state;
        g_signal_emit(slot, signals[IMS_STATE], 0);
    }
}

static gboolean read_registration(QtiSlot *slot, GBinderReader *reader)
{
    GBinderReader parcel;
    gboolean present;
    gint32 state;
    if (!gbinder_reader_start_parcelable(reader, &parcel, &present) || !present)
        return FALSE;
    const gboolean ok = gbinder_reader_read_int32(&parcel, &state);
    gbinder_reader_finish_parcelable(&parcel);
    if (ok) {
        slot->registration = state;
        update_ims_state(slot);
    }
    return ok;
}

static gboolean read_service_status(QtiSlot *slot, GBinderReader *reader)
{
    gint32 count;
    gboolean voice = FALSE;
    if (!gbinder_reader_read_int32(reader, &count) || count < -1 || count > MAX_SERVICES)
        return FALSE;
    for (gint32 i = 0; i < count; i++) {
        GBinderReader parcel;
        gboolean present, valid;
        gint32 type, status;
        if (!gbinder_reader_start_parcelable(reader, &parcel, &present))
            return FALSE;
        if (!present)
            continue;
        const gboolean ok = gbinder_reader_read_bool(&parcel, &valid) &&
            gbinder_reader_read_int32(&parcel, &type) &&
            gbinder_reader_read_int32(&parcel, &status);
        gbinder_reader_finish_parcelable(&parcel);
        if (!ok)
            return FALSE;
        if (valid && type == QTI_VOICE && status == QTI_VOICE_ENABLED)
            voice = TRUE;
    }
    slot->voice = voice;
    update_ims_state(slot);
    return TRUE;
}

static gboolean read_call(GBinderReader *reader, GPtrArray *calls)
{
    GBinderReader parcel;
    gboolean present, multiparty, incoming, voice, voice_privacy;
    gint32 state, id, toa, als, presentation;
    char *number = NULL, *name = NULL;
    if (!gbinder_reader_start_parcelable(reader, &parcel, &present) || !present)
        return FALSE;
    gboolean ok = gbinder_reader_read_int32(&parcel, &state) &&
        gbinder_reader_read_int32(&parcel, &id) &&
        gbinder_reader_read_int32(&parcel, &toa) &&
        gbinder_reader_read_bool(&parcel, &multiparty) &&
        gbinder_reader_read_bool(&parcel, &incoming) &&
        gbinder_reader_skip_parcelable(&parcel) &&
        gbinder_reader_read_int32(&parcel, &als) &&
        gbinder_reader_read_bool(&parcel, &voice) &&
        gbinder_reader_read_bool(&parcel, &voice_privacy) &&
        gbinder_reader_read_nullable_string16(&parcel, &number) &&
        gbinder_reader_read_int32(&parcel, &presentation) &&
        gbinder_reader_read_nullable_string16(&parcel, &name);
    gbinder_reader_finish_parcelable(&parcel);
    if (ok && state >= QTI_CALL_ACTIVE && state <= QTI_CALL_WAITING) {
        if (id < 1 || id > 255 || has_call(calls, id)) {
            ok = FALSE;
        } else {
            BinderExtCallInfo *call = g_new0(BinderExtCallInfo, 1);
            call->call_id = id;
            call->type = voice ? BINDER_EXT_CALL_TYPE_VOICE : BINDER_EXT_CALL_TYPE_UNKNOWN;
            call->state = state - QTI_CALL_ACTIVE;
            call->flags = BINDER_EXT_CALL_FLAG_IMS |
                (multiparty ? BINDER_EXT_CALL_FLAG_MPTY : 0) |
                (incoming ? BINDER_EXT_CALL_FLAG_INCOMING : 0);
            call->toa = toa;
            call->number = g_steal_pointer(&number);
            call->name = g_steal_pointer(&name);
            g_ptr_array_add(calls, call);
        }
    }
    g_free(number);
    g_free(name);
    return ok;
}

static gboolean read_calls(QtiSlot *slot, GBinderReader *reader)
{
    gint32 count;
    if (!gbinder_reader_read_int32(reader, &count) || count < 0 || count > MAX_CALLS)
        return FALSE;
    GPtrArray *calls = g_ptr_array_new_null_terminated(count, call_free, TRUE);
    for (gint32 i = 0; i < count; i++) {
        if (!read_call(reader, calls)) {
            g_ptr_array_unref(calls);
            return FALSE;
        }
    }
    replace_calls(slot, calls, BINDER_EXT_CALL_DISCONNECT_REMOTE);
    return TRUE;
}

static GBinderLocalReply *handle_callback(GBinderLocalObject *object,
    GBinderRemoteRequest *request, guint code, guint flags, int *status, gpointer data)
{
    QtiSlot *slot = data;
    const char *iface = gbinder_remote_request_interface(request);
    const gboolean response = !g_strcmp0(iface, QTI_IMS_RESPONSE);
    GBinderReader reader;

    *status = -EBADMSG;
    if (!response && g_strcmp0(iface, QTI_IMS_INDICATION))
        return NULL;

    if (!(flags & GBINDER_TX_FLAG_ONEWAY)) {
        if (code != QTI_GET_VERSION && code != QTI_GET_HASH)
            return NULL;
        GBinderLocalReply *reply = gbinder_local_object_new_reply(object);
        GBinderWriter writer;
        gbinder_local_reply_init_writer(reply, &writer);
        gbinder_writer_append_int32(&writer, 0); /* AStatus OK */
        if (code == QTI_GET_VERSION)
            gbinder_writer_append_int32(&writer, QTI_IMS_VERSION);
        else
            gbinder_writer_append_string16(&writer, QTI_IMS_HASH);
        *status = 0;
        return reply;
    }

    if (slot->stopping || (object != slot->responses && object != slot->indications))
        return NULL;
    g_object_ref(slot);
    gbinder_remote_request_init_reader(request, &reader);
    gboolean ok = TRUE;
    if (response) {
        gint32 serial, error;
        ok = gbinder_reader_read_int32(&reader, &serial) &&
            gbinder_reader_read_int32(&reader, &error);
        if (ok) {
            if (code == QTI_RESPONSE_GET_REGISTRATION && serial == REGISTRATION_QUERY)
                ok = error || read_registration(slot, &reader);
            else if (code == QTI_RESPONSE_QUERY_SERVICE && serial == SERVICE_QUERY)
                ok = error || read_service_status(slot, &reader);
            else
                complete_request(slot, serial, code, error == 0);
        }
    } else {
        switch (code) {
        case QTI_INDICATION_CALLS:
            ok = read_calls(slot, &reader);
            break;
        case QTI_INDICATION_REGISTRATION:
            ok = read_registration(slot, &reader);
            break;
        case QTI_INDICATION_SERVICE:
            ok = read_service_status(slot, &reader);
            break;
        }
    }
    g_object_unref(slot);
    *status = ok ? 0 : -EBADMSG;
    return NULL;
}

static gboolean check_interface(GBinderClient *client)
{
    GBinderWriter writer;
    GBinderLocalRequest *request = qti_vendor_request(client, &writer);
    GBinderRemoteReply *reply = gbinder_client_transact_sync_reply(
        client, QTI_GET_VERSION, request, NULL);
    gbinder_local_request_unref(request);
    GBinderReader reader;
    gint32 status, version;
    if (!reply)
        return FALSE;
    gbinder_remote_reply_init_reader(reply, &reader);
    gboolean ok = gbinder_reader_read_int32(&reader, &status) && !status &&
        gbinder_reader_read_int32(&reader, &version) && version == QTI_IMS_VERSION;
    gbinder_remote_reply_unref(reply);
    if (!ok)
        return FALSE;
    request = qti_vendor_request(client, &writer);
    reply = gbinder_client_transact_sync_reply(client, QTI_GET_HASH, request, NULL);
    gbinder_local_request_unref(request);
    if (!reply)
        return FALSE;
    gbinder_remote_reply_init_reader(reply, &reader);
    char *hash = NULL;
    ok = gbinder_reader_read_int32(&reader, &status) && !status &&
        gbinder_reader_read_nullable_string16(&reader, &hash) && !g_strcmp0(hash, QTI_IMS_HASH);
    g_free(hash);
    gbinder_remote_reply_unref(reply);
    return ok;
}

static gboolean set_callbacks(QtiSlot *slot)
{
    GBinderWriter writer;
    GBinderLocalRequest *request = qti_vendor_request(slot->client, &writer);
    GBinderReader reader;
    gint32 status;
    gbinder_writer_append_local_object(&writer, slot->responses);
    gbinder_writer_append_local_object(&writer, slot->indications);
    GBinderRemoteReply *reply = gbinder_client_transact_sync_reply(
        slot->client, QTI_SET_CALLBACK, request, NULL);
    gbinder_local_request_unref(request);
    if (!reply)
        return FALSE;
    gbinder_remote_reply_init_reader(reply, &reader);
    gboolean ok = gbinder_reader_read_int32(&reader, &status) && !status;
    gbinder_remote_reply_unref(reply);
    return ok;
}

static void drop_connection(QtiSlot *slot)
{
    gbinder_remote_object_remove_handler(slot->remote, slot->death);
    slot->death = 0;
    g_clear_pointer(&slot->remote, gbinder_remote_object_unref);
    g_clear_pointer(&slot->client, gbinder_client_unref);
    g_clear_pointer(&slot->responses, gbinder_local_object_drop);
    g_clear_pointer(&slot->indications, gbinder_local_object_drop);
}

static void peer_died(GBinderRemoteObject *remote, gpointer data)
{
    QtiSlot *slot = g_object_ref(data);
    g_assert(remote == slot->remote);
    drop_connection(slot);
    GList *keys = g_hash_table_get_keys(slot->pending);
    for (GList *key = keys; key; key = key->next)
        complete_request(slot, GPOINTER_TO_UINT(key->data), 0, FALSE);
    g_list_free(keys);
    slot->registration = 0;
    slot->voice = FALSE;
    update_ims_state(slot);
    if (slot->calls->len)
        replace_calls(slot, g_ptr_array_new_null_terminated(0, call_free, TRUE),
            BINDER_EXT_CALL_DISCONNECT_ERROR);
    if (!slot->stopping)
        slot->retry = g_timeout_add_seconds(RECONNECT_SECS, connect_slot, slot);
    g_object_unref(slot);
}

static GBinderLocalRequest *serial_request(QtiSlot *slot, guint serial, GBinderWriter *writer)
{
    GBinderLocalRequest *request = qti_vendor_request(slot->client, writer);
    gbinder_writer_append_int32(writer, serial);
    return request;
}

static void query(QtiSlot *slot, guint code, guint serial)
{
    GBinderWriter writer;
    GBinderLocalRequest *request = serial_request(slot, serial, &writer);
    gbinder_client_transact_sync_oneway(slot->client, code, request);
    gbinder_local_request_unref(request);
}

static gboolean connect_slot(gpointer data)
{
    QtiSlot *slot = data;
    GBinderRemoteObject *remote = gbinder_servicemanager_get_service_sync(
        slot->manager, slot->instance, NULL);
    if (!remote)
        return G_SOURCE_CONTINUE;

    slot->remote = gbinder_remote_object_ref(remote);
    slot->client = gbinder_client_new(remote, QTI_IMS);
    if (!check_interface(slot->client)) {
        drop_connection(slot);
        return G_SOURCE_CONTINUE;
    }
    slot->responses = gbinder_servicemanager_new_local_object(slot->manager,
        QTI_IMS_RESPONSE, handle_callback, slot);
    slot->indications = gbinder_servicemanager_new_local_object(slot->manager,
        QTI_IMS_INDICATION, handle_callback, slot);
    if (!slot->responses || !slot->indications) {
        drop_connection(slot);
        return G_SOURCE_CONTINUE;
    }
    gbinder_local_object_set_stability(slot->responses, GBINDER_STABILITY_VINTF);
    gbinder_local_object_set_stability(slot->indications, GBINDER_STABILITY_VINTF);
    if (!set_callbacks(slot)) {
        drop_connection(slot);
        return G_SOURCE_CONTINUE;
    }
    slot->death = gbinder_remote_object_add_death_handler(remote, peer_died, slot);
    slot->retry = 0;
    g_message("qti: connected to %s (stable AIDL v%d)", slot->instance, QTI_IMS_VERSION);
    query(slot, QTI_GET_REGISTRATION, REGISTRATION_QUERY);
    query(slot, QTI_QUERY_SERVICE, SERVICE_QUERY);
    return G_SOURCE_REMOVE;
}

static guint next_serial(QtiSlot *slot)
{
    do {
        if (++slot->serial >= SERVICE_QUERY)
            slot->serial = 1;
    } while (g_hash_table_contains(slot->pending, GUINT_TO_POINTER(slot->serial)));
    return slot->serial;
}

static guint submit(QtiSlot *slot, guint serial, guint code, guint response,
    GBinderLocalRequest *request, BinderExtImsResultFunc ims,
    BinderExtCallResultFunc call, GDestroyNotify destroy, gpointer data)
{
    const int status = gbinder_client_transact_sync_oneway(slot->client, code, request);
    gbinder_local_request_unref(request);
    if (status)
        return 0;

    Pending *pending = g_new0(Pending, 1);
    *pending = (Pending){ slot, serial, response, 0, ims, call, destroy, data };
    pending->timer = g_timeout_add_seconds(REQUEST_SECS, request_expired, pending);
    g_hash_table_insert(slot->pending, GUINT_TO_POINTER(serial), pending);
    return serial;
}

static BINDER_EXT_IMS_STATE ims_state(BinderExtIms *ext)
{
    return ((QtiSlot *)ext)->state;
}

static guint ims_set_registration(BinderExtIms *ext, BINDER_EXT_IMS_REGISTRATION state,
    BinderExtImsResultFunc complete, GDestroyNotify destroy, gpointer data)
{
    QtiSlot *slot = (QtiSlot *)ext;
    if (!slot->client)
        return 0;
    GBinderWriter writer;
    guint serial = next_serial(slot);
    GBinderLocalRequest *request = serial_request(slot, serial, &writer);
    gbinder_writer_append_int32(&writer, state == BINDER_EXT_IMS_REGISTRATION_ON ?
        QTI_REGISTERED : QTI_NOT_REGISTERED);
    return submit(slot, serial, QTI_SET_REGISTRATION, QTI_RESPONSE_SET_REGISTRATION,
        request, complete, NULL, destroy, data);
}

static const BinderExtCallInfo *const *get_calls(BinderExtCall *ext)
{
    static const BinderExtCallInfo *const empty[] = { NULL };
    const GPtrArray *calls = ((QtiSlot *)ext)->calls;
    return calls->len ? (const BinderExtCallInfo *const *)calls->pdata : empty;
}

static guint dial(BinderExtCall *ext, const char *number, BINDER_EXT_TOA toa,
    BINDER_EXT_CALL_CLIR clir, BINDER_EXT_CALL_DIAL_FLAGS flags,
    BinderExtCallResultFunc complete, GDestroyNotify destroy, gpointer data)
{
    QtiSlot *slot = (QtiSlot *)ext;
    if (!slot->client || !number || !*number || flags)
        return 0;
    (void)toa; /* The international prefix is already part of number. */
    GBinderWriter writer, dial_request, details;
    guint serial = next_serial(slot);
    GBinderLocalRequest *request = serial_request(slot, serial, &writer);
    gbinder_writer_start_parcelable(&writer, &dial_request);
    gbinder_writer_append_string16(&dial_request, number);
    gbinder_writer_append_int32(&dial_request, clir + 1);
    gbinder_writer_start_parcelable(&dial_request, &details);
    gbinder_writer_append_int32(&details, QTI_VOICE);
    gbinder_writer_append_int32(&details, QTI_PS);
    gbinder_writer_finish_parcelable(&details);
    /* The remaining fields are default-initialized by the V7 parcel reader. */
    gbinder_writer_finish_parcelable(&dial_request);
    return submit(slot, serial, QTI_DIAL, QTI_RESPONSE_DIAL,
        request, NULL, complete, destroy, data);
}

static guint answer(BinderExtCall *ext, BINDER_EXT_CALL_ANSWER_FLAGS flags,
    BinderExtCallResultFunc complete, GDestroyNotify destroy, gpointer data)
{
    QtiSlot *slot = (QtiSlot *)ext;
    if (!slot->client || flags)
        return 0;
    GBinderWriter writer, parcel;
    guint serial = next_serial(slot);
    GBinderLocalRequest *request = serial_request(slot, serial, &writer);
    gbinder_writer_start_parcelable(&writer, &parcel);
    gbinder_writer_append_int32(&parcel, QTI_VOICE);
    gbinder_writer_append_int32(&parcel, QTI_PRESENTATION_DEFAULT);
    gbinder_writer_append_int32(&parcel, QTI_RTT_DISABLED);
    gbinder_writer_finish_parcelable(&parcel);
    return submit(slot, serial, QTI_ANSWER, QTI_RESPONSE_ANSWER,
        request, NULL, complete, destroy, data);
}

static guint hangup(BinderExtCall *ext, guint id, BINDER_EXT_CALL_HANGUP_REASON reason,
    BINDER_EXT_CALL_HANGUP_FLAGS flags, BinderExtCallResultFunc complete,
    GDestroyNotify destroy, gpointer data)
{
    QtiSlot *slot = (QtiSlot *)ext;
    if (!slot->client || !has_call(slot->calls, id) || flags)
        return 0;
    GBinderWriter writer, parcel;
    guint serial = next_serial(slot);
    GBinderLocalRequest *request = serial_request(slot, serial, &writer);
    gbinder_writer_start_parcelable(&writer, &parcel);
    gbinder_writer_append_int32(&parcel, id);
    if (reason != BINDER_EXT_CALL_HANGUP_TERMINATE) {
        GBinderWriter cause;
        gbinder_writer_append_bool(&parcel, FALSE); /* multiParty */
        gbinder_writer_append_string16(&parcel, "");
        gbinder_writer_append_int32(&parcel, G_MAXINT); /* unspecified conf_id */
        gbinder_writer_start_parcelable(&parcel, &cause);
        gbinder_writer_append_int32(&cause, reason == BINDER_EXT_CALL_HANGUP_REJECT ?
            502 : 501); /* V7 USER_REJECT or USER_BUSY */
        gbinder_writer_finish_parcelable(&cause);
    }
    gbinder_writer_finish_parcelable(&parcel);
    return submit(slot, serial, QTI_HANGUP, QTI_RESPONSE_HANGUP,
        request, NULL, complete, destroy, data);
}

static void cancel_request(QtiSlot *slot, guint id)
{
    g_hash_table_remove(slot->pending, GUINT_TO_POINTER(id));
}

static void ims_cancel(BinderExtIms *ext, guint id)
{
    cancel_request((QtiSlot *)ext, id);
}

static void call_cancel(BinderExtCall *ext, guint id)
{
    cancel_request((QtiSlot *)ext, id);
}

static gulong ims_add_handler(BinderExtIms *ext, BinderExtImsFunc handler, gpointer data)
{
    return g_signal_connect(ext, "ims-state", G_CALLBACK(handler), data);
}

static void ims_remove_handler(BinderExtIms *ext, gulong id)
{
    g_signal_handler_disconnect(ext, id);
}

static gulong call_add_handler(BinderExtCall *ext, BinderExtCallFunc handler, gpointer data)
{
    return g_signal_connect(ext, "calls-changed", G_CALLBACK(handler), data);
}

static gulong disconnect_add_handler(BinderExtCall *ext,
    BinderExtCallDisconnectFunc handler, gpointer data)
{
    return g_signal_connect(ext, "call-disconnected", G_CALLBACK(handler), data);
}

static void call_remove_handler(BinderExtCall *ext, gulong id)
{
    g_signal_handler_disconnect(ext, id);
}

static void ims_interface_init(BinderExtImsInterface *iface)
{
    iface->version = BINDER_EXT_IMS_INTERFACE_VERSION;
    iface->flags = BINDER_EXT_IMS_INTERFACE_FLAG_VOICE_SUPPORT;
    iface->get_state = ims_state;
    iface->set_registration = ims_set_registration;
    iface->cancel = ims_cancel;
    iface->add_state_handler = ims_add_handler;
    iface->remove_handler = ims_remove_handler;
}

static void call_interface_init(BinderExtCallInterface *iface)
{
    iface->version = BINDER_EXT_CALL_INTERFACE_VERSION;
    iface->flags = BINDER_EXT_CALL_INTERFACE_FLAG_IMS_SUPPORT |
        BINDER_EXT_CALL_INTERFACE_FLAG_IMS_REQUIRED;
    iface->get_calls = get_calls;
    iface->dial = dial;
    iface->answer = answer;
    iface->hangup = hangup;
    iface->cancel = call_cancel;
    iface->add_calls_changed_handler = call_add_handler;
    iface->add_disconnect_handler = disconnect_add_handler;
    iface->remove_handler = call_remove_handler;
}

static gpointer get_interface(BinderExtSlot *ext, GType iface)
{
    return iface == BINDER_EXT_TYPE_IMS || iface == BINDER_EXT_TYPE_CALL ? ext : NULL;
}

static void stop_slot(BinderExtSlot *ext)
{
    QtiSlot *slot = (QtiSlot *)ext;
    slot->stopping = TRUE;
    if (slot->retry) {
        g_source_remove(slot->retry);
        slot->retry = 0;
    }
    drop_connection(slot);
    g_hash_table_remove_all(slot->pending);
}

static void finalize_slot(GObject *obj)
{
    QtiSlot *slot = (QtiSlot *)obj;
    stop_slot((BinderExtSlot *)slot);
    gbinder_servicemanager_unref(slot->manager);
    g_hash_table_unref(slot->pending);
    g_ptr_array_unref(slot->calls);
    g_free(slot->instance);
    G_OBJECT_CLASS(qti_slot_parent_class)->finalize(obj);
}

static void qti_slot_init(QtiSlot *slot)
{
    slot->pending = g_hash_table_new_full(g_direct_hash, g_direct_equal, NULL, pending_free);
    slot->calls = g_ptr_array_new_null_terminated(0, call_free, TRUE);
}

static void qti_slot_class_init(QtiSlotClass *klass)
{
    G_OBJECT_CLASS(klass)->finalize = finalize_slot;
    klass->get_interface = get_interface;
    klass->shutdown = stop_slot;
    GType type = G_TYPE_FROM_CLASS(klass);
    signals[IMS_STATE] = g_signal_new("ims-state", type,
        G_SIGNAL_RUN_LAST, 0, NULL, NULL, NULL, G_TYPE_NONE, 0);
    signals[CALLS_CHANGED] = g_signal_new("calls-changed", type,
        G_SIGNAL_RUN_LAST, 0, NULL, NULL, NULL, G_TYPE_NONE, 0);
    signals[DISCONNECTED] = g_signal_new("call-disconnected", type,
        G_SIGNAL_RUN_LAST, 0, NULL, NULL, NULL, G_TYPE_NONE, 2, G_TYPE_UINT, G_TYPE_UINT);
}

static BinderExtSlot *new_slot(BinderExtPlugin *plugin, RadioInstance *radio,
    GHashTable *params)
{
    (void)plugin;
    (void)params;
    if (!radio || radio->slot_index < 0 || radio->slot_index > 1)
        return NULL;
    GBinderServiceManager *manager = gbinder_servicemanager_new2("/dev/binder", "aidl5", "aidl3");
    if (!manager)
        return NULL;
    QtiSlot *slot = g_object_new(qti_slot_get_type(), NULL);
    slot->manager = manager;
    slot->instance = g_strdup_printf(QTI_IMS "/imsradio%d", radio->slot_index);
    slot->retry = g_timeout_add_seconds(1, connect_slot, slot);
    return (BinderExtSlot *)slot;
}

static void qti_plugin_init(QtiPlugin *plugin)
{
    (void)plugin;
}

static void qti_plugin_class_init(QtiPluginClass *klass)
{
    klass->plugin_name = "qti";
    klass->new_slot = new_slot;
}

static int register_plugin(void)
{
    BinderExtPlugin *plugin = g_object_new(qti_plugin_get_type(), NULL);
    binder_ext_plugin_register(plugin);
    binder_ext_plugin_unref(plugin);
    return 0;
}

static void unregister_plugin(void)
{
    binder_ext_plugin_unregister("qti");
}

OFONO_PLUGIN_DEFINE(qti, "Qualcomm stable AIDL v7 IMS extension", OFONO_VERSION,
    OFONO_PLUGIN_PRIORITY_HIGH, register_plugin, unregister_plugin)
