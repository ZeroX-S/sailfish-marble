/* SPDX-License-Identifier: GPL-2.0-only */
/* Device-free QEMU fixture for the shipped Sailfish oFono binaries. */
#include "qti-ims-v7.h"

#include <errno.h>
#include <gbinder.h>
#include <radio_config_types.h>
#include <radio_types.h>
#include <stdio.h>
#include <unistd.h>

#define HIDL(ver, iface) "android.hardware.radio@" ver "::" iface
#define FIXTURE_IMSI "001010000000001"
#define HIDL_BASE "android.hidl.base@1.0::IBase"

typedef struct {
    GBinderRemoteObject *response, *indication;
    int power;
    gboolean allow;
} MockRadio;

typedef struct {
    GBinderClient *response, *indication;
    gint32 registration;
    gint32 call;
    gboolean incoming;
} MockIms;

static const char *const radio_chain[] = {
    HIDL("1.5", "IRadio"), HIDL("1.4", "IRadio"), HIDL("1.3", "IRadio"),
    HIDL("1.2", "IRadio"), HIDL("1.1", "IRadio"), HIDL("1.0", "IRadio"), HIDL_BASE, NULL
};
static const char *const config_chain[] = {
    RADIO_CONFIG_1_1, RADIO_CONFIG_1_0, HIDL_BASE, NULL
};

static GBinderLocalReply *handle_config(GBinderLocalObject *object,
    GBinderRemoteRequest *request, guint code, guint flags, int *status, gpointer data)
{
    GBinderRemoteObject **response = data;
    GBinderReader reader;
    *status = 0;
    gbinder_remote_request_init_reader(request, &reader);
    if (code == RADIO_CONFIG_REQ_SET_RESPONSE_FUNCTIONS) {
        g_clear_pointer(response, gbinder_remote_object_unref);
        *response = gbinder_reader_read_object(&reader);
        g_assert(*response);
        GBinderLocalReply *reply = gbinder_local_object_new_reply(object);
        gbinder_local_reply_append_int32(reply, 0);
        return reply;
    }
    guint resp;
    const char *iface = RADIO_CONFIG_RESPONSE_1_1;
    switch (code) {
    case RADIO_CONFIG_REQ_GET_SIM_SLOTS_STATUS:
        resp = RADIO_CONFIG_RESP_GET_SIM_SLOTS_STATUS;
        iface = RADIO_CONFIG_RESPONSE_1_0;
        break;
    case RADIO_CONFIG_REQ_GET_PHONE_CAPABILITY:
        resp = RADIO_CONFIG_RESP_GET_PHONE_CAPABILITY;
        break;
    case RADIO_CONFIG_REQ_SET_PREFERRED_DATA_MODEM:
        resp = RADIO_CONFIG_RESP_SET_PREFERRED_DATA_MODEM;
        break;
    default:
        return NULL;
    }
    g_assert(*response && (flags & GBINDER_TX_FLAG_ONEWAY));
    guint32 serial;
    g_assert(gbinder_reader_read_uint32(&reader, &serial));
    const RadioResponseInfo info = { RADIO_RESP_SOLICITED, serial,
        code == RADIO_CONFIG_REQ_SET_PREFERRED_DATA_MODEM ? RADIO_ERROR_NONE :
            RADIO_ERROR_REQUEST_NOT_SUPPORTED };
    GBinderClient *client = gbinder_client_new(*response, iface);
    GBinderLocalRequest *req = gbinder_client_new_request(client);
    GBinderWriter writer;
    gbinder_local_request_init_writer(req, &writer);
    gbinder_writer_append_buffer_object(&writer, &info, sizeof(info));
    g_assert_cmpint(gbinder_client_transact_sync_oneway(client, resp, req), ==, 0);
    gbinder_local_request_unref(req);
    gbinder_client_unref(client);
    return NULL;
}

static unsigned response_code(guint code, const char **iface)
{
    *iface = HIDL("1.0", "IRadioResponse");
    switch (code) {
#define MATCH_10(req, resp, lower, upper) case req: return resp;
        RADIO_CALL_1_0(MATCH_10)
#undef MATCH_10
#define MATCH_15(req, resp, lower, upper, suffix) \
        case req: *iface = HIDL("1.5", "IRadioResponse"); return resp;
        RADIO_CALL_1_5_(MATCH_15)
#undef MATCH_15
    case RADIO_REQ_GET_PREFERRED_NETWORK_TYPE_BITMAP:
    case RADIO_REQ_SET_PREFERRED_NETWORK_TYPE_BITMAP:
        *iface = HIDL("1.4", "IRadioResponse");
        return code == RADIO_REQ_GET_PREFERRED_NETWORK_TYPE_BITMAP ?
            RADIO_RESP_GET_PREFERRED_NETWORK_TYPE_BITMAP : RADIO_RESP_SET_PREFERRED_NETWORK_TYPE_BITMAP;
    default:
        return 0;
    }
}

static void radio_event(MockRadio *radio, guint code, int value, gboolean has_value)
{
    GBinderClient *client = gbinder_client_new(radio->indication, HIDL("1.0", "IRadioIndication"));
    GBinderLocalRequest *req = gbinder_client_new_request(client);
    gbinder_local_request_append_int32(req, RADIO_IND_UNSOLICITED);
    if (has_value)
        gbinder_local_request_append_int32(req, value);
    g_assert_cmpint(gbinder_client_transact_sync_oneway(client, code, req), ==, 0);
    gbinder_local_request_unref(req);
    gbinder_client_unref(client);
}

static gboolean announce_radio(gpointer data)
{
    MockRadio *radio = data;
    radio_event(radio, RADIO_IND_RIL_CONNECTED, 0, FALSE);
    radio_event(radio, RADIO_IND_RADIO_STATE_CHANGED, radio->power, TRUE);
    return G_SOURCE_REMOVE;
}

static const GBinderWriterField app_fields[] = {
    GBINDER_WRITER_FIELD_HIDL_STRING(RadioAppStatus, aid),
    GBINDER_WRITER_FIELD_HIDL_STRING(RadioAppStatus, label),
    GBINDER_WRITER_FIELD_END()
};
static const GBinderWriterType app_type = {
    GBINDER_WRITER_STRUCT_NAME_AND_SIZE(RadioAppStatus), app_fields
};
static const GBinderWriterField card_fields[] = {
    GBINDER_WRITER_FIELD_HIDL_VEC(RadioCardStatus, apps, &app_type),
    GBINDER_WRITER_FIELD_END()
};
static const GBinderWriterType card_type = {
    GBINDER_WRITER_STRUCT_NAME_AND_SIZE(RadioCardStatus), card_fields
};
static const GBinderWriterField registration_fields[] = {
    GBINDER_WRITER_FIELD_HIDL_STRING(RadioRegStateResult_1_5, registeredPlmn),
    GBINDER_WRITER_FIELD_END()
};
static const GBinderWriterType registration_type = {
    GBINDER_WRITER_STRUCT_NAME_AND_SIZE(RadioRegStateResult_1_5), registration_fields
};
static const GBinderWriterField icc_fields[] = {
    GBINDER_WRITER_FIELD_HIDL_STRING(RadioIccIoResult, response),
    GBINDER_WRITER_FIELD_END()
};
static const GBinderWriterType icc_type = {
    GBINDER_WRITER_STRUCT_NAME_AND_SIZE(RadioIccIoResult), icc_fields
};

static void send_radio_reply(MockRadio *radio, guint code, guint32 serial, GBinderReader *reader)
{
    const char *iface;
    const guint response = response_code(code, &iface);
    if (!response)
        return;

    GBinderClient *client = gbinder_client_new(radio->response, iface);
    GBinderLocalRequest *req = gbinder_client_new_request(client);
    GBinderWriter writer;
    RadioResponseInfo info = { RADIO_RESP_SOLICITED, serial, RADIO_ERROR_NONE };
    RadioRegStateResult_1_5 reg = {
        .regState = RADIO_REG_STATE_REG_HOME,
        .rat = RADIO_TECH_LTE,
        .registeredPlmn = { .data.str = "00101", .len = 5 },
    };
    const RadioAppStatus app = {
        .appType = RADIO_APP_TYPE_USIM, .appState = RADIO_APP_STATE_READY,
        .aid = { .data.str = "A0000000871002", .len = 14 },
        .label = { .data.str = "USIM", .len = 4 },
        .pin1 = RADIO_PIN_STATE_ENABLED_VERIFIED,
    };
    const RadioCardStatus card = {
        .cardState = RADIO_CARD_STATE_PRESENT,
        .universalPinState = RADIO_PIN_STATE_ENABLED_VERIFIED,
        .gsmUmtsSubscriptionAppIndex = 0,
        .cdmaSubscriptionAppIndex = -1, .imsSubscriptionAppIndex = -1,
        .apps = { .data.ptr = &app, .count = 1 },
    };
    gboolean flag = FALSE;
    RadioIccIoResult icc = { .sw1 = 0x90, .response = { .data.str = "" } };

    gbinder_local_request_init_writer(req, &writer);
    gbinder_writer_append_buffer_object(&writer, &info, sizeof(info));
    switch (code) {
    case RADIO_REQ_GET_ICC_CARD_STATUS:
        gbinder_writer_append_struct(&writer, &card, &card_type, NULL);
        break;
    case RADIO_REQ_GET_IMSI_FOR_APP:
        gbinder_writer_append_hidl_string(&writer, FIXTURE_IMSI);
        break;
    case RADIO_REQ_ICC_IO_FOR_APP: {
        const RadioIccIo *cmd = gbinder_reader_read_hidl_struct(reader, RadioIccIo);
        g_assert(cmd);
        if (cmd->fileId == 0x2fe2 && cmd->command == 0xc0)
            icc.response.data.str = "620B8202412183022FE280010A";
        else if (cmd->fileId == 0x2fe2 && cmd->command == 0xb0)
            icc.response.data.str = "980100000000000000F1";
        else if (cmd->fileId == 0x6fad && cmd->command == 0xc0)
            icc.response.data.str = "620B8202412183026FAD800104";
        else if (cmd->fileId == 0x6fad && cmd->command == 0xb0)
            icc.response.data.str = "00000002";
        else {
            icc.sw1 = 0x6a;
            icc.sw2 = 0x82;
        }
        icc.response.len = strlen(icc.response.data.str);
        gbinder_writer_append_struct(&writer, &icc, &icc_type, NULL);
        break;
    }
    case RADIO_REQ_GET_DEVICE_IDENTITY:
        gbinder_writer_append_hidl_string(&writer, "000000000000000");
        gbinder_writer_append_hidl_string(&writer, "00");
        gbinder_writer_append_hidl_string(&writer, "");
        gbinder_writer_append_hidl_string(&writer, "");
        break;
    case RADIO_REQ_GET_FACILITY_LOCK_FOR_APP:
        gbinder_writer_append_int32(&writer, 0);
        break;
    case RADIO_REQ_GET_OPERATOR:
        gbinder_writer_append_hidl_string(&writer, "Fixture");
        gbinder_writer_append_hidl_string(&writer, "Fixture");
        gbinder_writer_append_hidl_string(&writer, "00101");
        break;
    case RADIO_REQ_GET_DATA_REGISTRATION_STATE_1_5:
    case RADIO_REQ_GET_VOICE_REGISTRATION_STATE_1_5:
        if (code == RADIO_REQ_GET_DATA_REGISTRATION_STATE_1_5) {
            if (access("/run/fixture-deny-registration", F_OK) == 0)
                reg.regState = RADIO_REG_STATE_REG_DENIED;
            g_message("fixture getDataRegistrationState_1_5: serial=%u state=%d",
                serial, reg.regState);
        }
        gbinder_writer_append_struct(&writer, &reg, &registration_type, NULL);
        break;
    case RADIO_REQ_SET_RADIO_POWER:
    case RADIO_REQ_SET_RADIO_POWER_1_5:
        g_assert(gbinder_reader_read_bool(reader, &flag));
        radio->power = flag ? RADIO_STATE_ON : RADIO_STATE_OFF;
        break;
    case RADIO_REQ_SET_DATA_ALLOWED:
        g_assert(gbinder_reader_read_bool(reader, &flag));
        if (access("/run/fixture-fail-allow", F_OK) == 0)
            info.error = RADIO_ERROR_REQUEST_NOT_SUPPORTED;
        else
            radio->allow = flag;
        g_message("fixture setDataAllowed: allowed=%d error=%d", flag, info.error);
        break;
    case RADIO_REQ_GET_PREFERRED_NETWORK_TYPE:
        gbinder_writer_append_int32(&writer, 9);
        break;
    case RADIO_REQ_GET_PREFERRED_NETWORK_TYPE_BITMAP:
        gbinder_writer_append_int32(&writer, 1 << RADIO_TECH_LTE);
        break;
    case RADIO_REQ_GET_NETWORK_SELECTION_MODE:
        gbinder_writer_append_bool(&writer, FALSE);
        break;
    case RADIO_REQ_GET_DATA_CALL_LIST:
    case RADIO_REQ_GET_CURRENT_CALLS:
    case RADIO_REQ_GET_CELL_INFO_LIST:
        gbinder_writer_append_hidl_vec(&writer, NULL, 0, 1);
        break;
    case RADIO_REQ_GET_IMS_REGISTRATION_STATE:
        gbinder_writer_append_bool(&writer, FALSE);
        gbinder_writer_append_int32(&writer, 0);
        break;
    case RADIO_REQ_DIAL:
        g_error("fixture received CS dial");
        break;
    case RADIO_REQ_SET_INITIAL_ATTACH_APN_1_5:
    case RADIO_REQ_SET_DATA_PROFILE_1_5:
    case RADIO_REQ_SET_PREFERRED_NETWORK_TYPE_BITMAP:
    case RADIO_REQ_SET_PREFERRED_NETWORK_TYPE:
    case RADIO_REQ_SET_INDICATION_FILTER_1_5:
    case RADIO_REQ_SEND_DEVICE_STATE:
        break;
    default:
        info.error = RADIO_ERROR_REQUEST_NOT_SUPPORTED;
        break;
    }
    g_assert_cmpint(gbinder_client_transact_sync_oneway(client, response, req), ==, 0);
    gbinder_local_request_unref(req);
    gbinder_client_unref(client);
    if (code == RADIO_REQ_SET_RADIO_POWER || code == RADIO_REQ_SET_RADIO_POWER_1_5)
        radio_event(radio, RADIO_IND_RADIO_STATE_CHANGED, radio->power, TRUE);
}

static GBinderLocalReply *handle_radio(GBinderLocalObject *object,
    GBinderRemoteRequest *request, guint code, guint flags, int *status, gpointer data)
{
    MockRadio *radio = data;
    GBinderReader reader;
    GBinderLocalReply *reply = NULL;
    *status = 0;
    gbinder_remote_request_init_reader(request, &reader);
    if (code == RADIO_REQ_SET_RESPONSE_FUNCTIONS) {
        g_clear_pointer(&radio->response, gbinder_remote_object_unref);
        g_clear_pointer(&radio->indication, gbinder_remote_object_unref);
        radio->response = gbinder_reader_read_object(&reader);
        radio->indication = gbinder_reader_read_object(&reader);
        g_assert(radio->response && radio->indication);
        reply = gbinder_local_object_new_reply(object);
        gbinder_local_reply_append_int32(reply, 0);
        g_message("fixture radio setResponseFunctions");
        g_idle_add(announce_radio, radio);
    } else if (code != RADIO_REQ_RESPONSE_ACKNOWLEDGEMENT && radio->response) {
        guint32 serial;
        g_assert(flags & GBINDER_TX_FLAG_ONEWAY);
        g_assert(gbinder_reader_read_uint32(&reader, &serial));
        send_radio_reply(radio, code, serial, &reader);
    }
    return reply;
}

static void write_registration(GBinderWriter *writer, gint32 state)
{
    GBinderWriter info;
    gbinder_writer_start_parcelable(writer, &info);
    gbinder_writer_append_int32(&info, state);
    gbinder_writer_append_int32(&info, 0);
    gbinder_writer_append_string16(&info, "");
    gbinder_writer_append_int32(&info, RADIO_TECH_LTE);
    gbinder_writer_append_string16(&info, "");
    gbinder_writer_finish_parcelable(&info);
}

static void write_service(GBinderWriter *writer)
{
    gbinder_writer_append_int32(writer, 1);
    GBinderWriter service;
    gbinder_writer_start_parcelable(writer, &service);
    gbinder_writer_append_bool(&service, TRUE);
    gbinder_writer_append_int32(&service, QTI_VOICE);
    gbinder_writer_append_int32(&service, QTI_VOICE_ENABLED);
    gbinder_writer_append_int32(&service, 0);
    gbinder_writer_append_int32(&service, 0);
    gbinder_writer_append_int32(&service, QTI_RTT_DISABLED);
    gbinder_writer_finish_parcelable(&service);
}

static void send_ims(GBinderClient *client, guint code, GBinderLocalRequest *request)
{
    g_assert_cmpint(gbinder_client_transact_sync_oneway(client, code, request), ==, 0);
    gbinder_local_request_unref(request);
}

static void send_call_indication(MockIms *ims)
{
    GBinderLocalRequest *request = gbinder_client_new_request(ims->indication);
    GBinderWriter writer;
    gbinder_local_request_init_writer(request, &writer);
    gbinder_writer_append_int32(&writer, ims->call ? 1 : 0);
    if (ims->call) {
        GBinderWriter call;
        gbinder_writer_start_parcelable(&writer, &call);
        gbinder_writer_append_int32(&call, ims->call);
        gbinder_writer_append_int32(&call, 1);
        gbinder_writer_append_int32(&call, 129);
        gbinder_writer_append_bool(&call, FALSE);
        gbinder_writer_append_bool(&call, ims->incoming);
        gbinder_writer_append_null_parcelable(&call);
        gbinder_writer_append_int32(&call, 0);
        gbinder_writer_append_bool(&call, TRUE);
        gbinder_writer_append_bool(&call, FALSE);
        gbinder_writer_append_string16(&call, ims->incoming ? "10001" : "10000");
        gbinder_writer_append_int32(&call, 1);
        gbinder_writer_append_string16(&call, "");
        gbinder_writer_finish_parcelable(&call);
    }
    send_ims(ims->indication, QTI_INDICATION_CALLS, request);
}

static GBinderLocalReply *handle_ims(GBinderLocalObject *object,
    GBinderRemoteRequest *request, guint code, guint flags, int *status, gpointer data)
{
    MockIms *ims = data;
    GBinderReader reader;
    GBinderWriter writer;
    *status = 0;
    gbinder_remote_request_init_reader(request, &reader);
    if (!(flags & GBINDER_TX_FLAG_ONEWAY)) {
        GBinderLocalReply *reply = gbinder_local_object_new_reply(object);
        gbinder_local_reply_init_writer(reply, &writer);
        gbinder_writer_append_int32(&writer, 0);
        switch (code) {
        case QTI_GET_VERSION:
            gbinder_writer_append_int32(&writer, QTI_IMS_VERSION);
            break;
        case QTI_GET_HASH:
            gbinder_writer_append_string16(&writer, QTI_IMS_HASH);
            break;
        case QTI_SET_CALLBACK: {
            GBinderRemoteObject *response = gbinder_reader_read_object(&reader);
            GBinderRemoteObject *indication = gbinder_reader_read_object(&reader);
            g_assert(response && indication);
            g_clear_pointer(&ims->response, gbinder_client_unref);
            g_clear_pointer(&ims->indication, gbinder_client_unref);
            ims->response = gbinder_client_new(response, QTI_IMS_RESPONSE);
            ims->indication = gbinder_client_new(indication, QTI_IMS_INDICATION);
            gbinder_remote_object_unref(response);
            gbinder_remote_object_unref(indication);
            g_message("fixture IMS setCallback");
            break;
        }
        default:
            g_error("fixture unexpected synchronous IMS transaction %u", code);
        }
        return reply;
    }

    gint32 serial, value;
    gboolean calls_changed = FALSE;
    guint response = 0;
    g_assert(ims->response && gbinder_reader_read_int32(&reader, &serial));
    GBinderLocalRequest *callback = gbinder_client_new_request(ims->response);
    gbinder_local_request_init_writer(callback, &writer);
    gbinder_writer_append_int32(&writer, serial);
    gbinder_writer_append_int32(&writer, 0);
    switch (code) {
    case QTI_GET_REGISTRATION:
        response = QTI_RESPONSE_GET_REGISTRATION;
        write_registration(&writer, ims->registration);
        break;
    case QTI_QUERY_SERVICE:
        response = QTI_RESPONSE_QUERY_SERVICE;
        write_service(&writer);
        break;
    case QTI_SET_REGISTRATION:
        g_assert(gbinder_reader_read_int32(&reader, &ims->registration));
        response = QTI_RESPONSE_SET_REGISTRATION;
        break;
    case QTI_DIAL: {
        GBinderReader dial, details;
        gboolean present;
        char *number;
        g_assert(gbinder_reader_start_parcelable(&reader, &dial, &present) && present);
        g_assert(gbinder_reader_read_nullable_string16(&dial, &number));
        g_assert_cmpstr(number, ==, "10000");
        g_free(number);
        g_assert(gbinder_reader_read_int32(&dial, &value) && value == 1);
        g_assert(gbinder_reader_start_parcelable(&dial, &details, &present) && present);
        g_assert(gbinder_reader_read_int32(&details, &value) && value == QTI_VOICE);
        g_assert(gbinder_reader_read_int32(&details, &value) && value == QTI_PS);
        gbinder_reader_finish_parcelable(&details);
        gbinder_reader_finish_parcelable(&dial);
        response = QTI_RESPONSE_DIAL;
        ims->call = 3; /* DIALING */
        ims->incoming = FALSE;
        calls_changed = TRUE;
        g_message("fixture IMS dial 10000 (VOICE, PS)");
        break;
    }
    case QTI_ANSWER:
        g_assert(ims->incoming && ims->call == 5);
        response = QTI_RESPONSE_ANSWER;
        ims->call = QTI_CALL_ACTIVE;
        calls_changed = TRUE;
        g_message("fixture IMS answer");
        break;
    case QTI_HANGUP: {
        GBinderReader hangup;
        gboolean present;
        g_assert(gbinder_reader_start_parcelable(&reader, &hangup, &present) && present);
        g_assert(gbinder_reader_read_int32(&hangup, &value) && value == 1);
        gbinder_reader_finish_parcelable(&hangup);
        response = QTI_RESPONSE_HANGUP;
        ims->call = 0;
        calls_changed = TRUE;
        g_message("fixture IMS hangup");
        break;
    }
    default:
        g_error("fixture unexpected oneway IMS transaction %u", code);
    }
    send_ims(ims->response, response, callback);
    if (code == QTI_SET_REGISTRATION) {
        callback = gbinder_client_new_request(ims->indication);
        gbinder_local_request_init_writer(callback, &writer);
        write_registration(&writer, ims->registration);
        send_ims(ims->indication, QTI_INDICATION_REGISTRATION, callback);
    }
    if (calls_changed)
        send_call_indication(ims);
    return NULL;
}

static gboolean simulate_events(gpointer data)
{
    MockIms *ims = data;
    if (ims->indication && unlink("/run/fixture-incoming") == 0) {
        ims->incoming = TRUE;
        ims->call = 5; /* INCOMING */
        send_call_indication(ims);
    }
    return G_SOURCE_CONTINUE;
}

static gboolean simulate_network_change(gpointer data)
{
    MockRadio *radio = data;
    if (radio->indication && unlink("/run/fixture-network-change") == 0)
        radio_event(radio, RADIO_IND_NETWORK_STATE_CHANGED, 0, FALSE);
    return G_SOURCE_CONTINUE;
}

static GBinderLocalReply *stock_callback(GBinderLocalObject *object,
    GBinderRemoteRequest *request, guint code, guint flags, int *status, gpointer data)
{
    (void)object;
    (void)request;
    (void)code;
    (void)flags;
    (void)data;
    *status = 0;
    return NULL;
}

static int probe_stock(void)
{
    GBinderServiceManager *manager = gbinder_servicemanager_new2("/dev/binder", "aidl5", "aidl3");
    g_assert(manager && gbinder_servicemanager_wait(manager, 3000));
    for (guint slot = 0; slot < 2; slot++) {
        char *name = g_strdup_printf(QTI_IMS "/imsradio%u", slot);
        GBinderRemoteObject *remote = gbinder_servicemanager_get_service_sync(manager, name, NULL);
        g_assert(remote);
        GBinderClient *client = gbinder_client_new(remote, QTI_IMS);
        GBinderReader reader;
        gint32 status, version;
        GBinderWriter writer;
        GBinderLocalRequest *request = qti_vendor_request(client, &writer);
        GBinderRemoteReply *reply = gbinder_client_transact_sync_reply(client,
            QTI_GET_VERSION, request, NULL);
        gbinder_local_request_unref(request);
        g_assert(reply);
        gbinder_remote_reply_init_reader(reply, &reader);
        g_assert(gbinder_reader_read_int32(&reader, &status) && !status);
        g_assert(gbinder_reader_read_int32(&reader, &version) && version == QTI_IMS_VERSION);
        gbinder_remote_reply_unref(reply);
        request = qti_vendor_request(client, &writer);
        reply = gbinder_client_transact_sync_reply(client, QTI_GET_HASH, request, NULL);
        gbinder_local_request_unref(request);
        g_assert(reply);
        char *hash;
        gbinder_remote_reply_init_reader(reply, &reader);
        g_assert(gbinder_reader_read_int32(&reader, &status) && !status);
        g_assert(gbinder_reader_read_nullable_string16(&reader, &hash));
        g_assert_cmpstr(hash, ==, QTI_IMS_HASH);
        g_print("volte_stock_metadata=%s|version=%d|hash=%s\n", name, version, hash);
        g_free(hash);
        gbinder_remote_reply_unref(reply);

        GBinderLocalObject *responses = gbinder_servicemanager_new_local_object(manager,
            QTI_IMS_RESPONSE, stock_callback, NULL);
        GBinderLocalObject *indications = gbinder_servicemanager_new_local_object(manager,
            QTI_IMS_INDICATION, stock_callback, NULL);
        g_assert(responses && indications);
        gbinder_local_object_set_stability(responses, GBINDER_STABILITY_VINTF);
        gbinder_local_object_set_stability(indications, GBINDER_STABILITY_VINTF);
        request = qti_vendor_request(client, &writer);
        gbinder_writer_append_local_object(&writer, responses);
        gbinder_writer_append_local_object(&writer, indications);
        reply = gbinder_client_transact_sync_reply(client, QTI_SET_CALLBACK, request, NULL);
        gbinder_local_request_unref(request);
        g_assert(reply);
        gbinder_remote_reply_init_reader(reply, &reader);
        g_assert(gbinder_reader_read_int32(&reader, &status) && !status);
        gbinder_remote_reply_unref(reply);
        gbinder_local_object_drop(responses);
        gbinder_local_object_drop(indications);
        g_print("volte_stock_callback=%s|status=ok\n", name);
        g_free(name);
        gbinder_client_unref(client);
    }
    gbinder_servicemanager_unref(manager);
    return 0;
}

int main(int argc, char **argv)
{
    if (argc == 2 && !g_strcmp0(argv[1], "--probe-stock"))
        return probe_stock();
    g_assert_cmpint(argc, ==, 1);
    MockRadio radio = { .power = RADIO_STATE_OFF };
    MockIms ims = { .registration = QTI_REGISTERED };
    GBinderRemoteObject *config_response = NULL;
    GBinderServiceManager *hw = gbinder_servicemanager_new2("/dev/hwbinder", "hidl", "hidl");
    GBinderServiceManager *aidl = gbinder_servicemanager_new2("/dev/binder", "aidl5", "aidl3");
    g_assert(hw && gbinder_servicemanager_wait(hw, 3000));
    g_assert(aidl && gbinder_servicemanager_wait(aidl, 3000));
    GBinderLocalObject *ril = gbinder_servicemanager_new_local_object2(hw, radio_chain,
        handle_radio, &radio);
    GBinderLocalObject *config = gbinder_servicemanager_new_local_object2(hw, config_chain,
        handle_config, &config_response);
    GBinderLocalObject *imsradio = gbinder_servicemanager_new_local_object(aidl, QTI_IMS,
        handle_ims, &ims);
    g_assert(ril && config && imsradio);
    gbinder_local_object_set_stability(imsradio, GBINDER_STABILITY_VINTF);
    g_assert_cmpint(gbinder_servicemanager_add_service_sync(hw, "slot1", ril), ==, 0);
    g_assert_cmpint(gbinder_servicemanager_add_service_sync(hw, "default", config), ==, 0);
    g_assert_cmpint(gbinder_servicemanager_add_service_sync(aidl, QTI_IMS "/imsradio0", imsradio), ==, 0);
    g_message("fixture radio services ready");
    g_timeout_add(250, simulate_events, &ims);
    g_timeout_add(250, simulate_network_change, &radio);
    g_main_loop_run(g_main_loop_new(NULL, FALSE));
    return 0;
}
