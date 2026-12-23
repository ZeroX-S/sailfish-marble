// SPDX-License-Identifier: GPL-2.0-only
// Shared protocol implementation from the physical Wi-Fi HIDL probe.
#include "wifi-hidl-client.h"
#include <gbinder.h>

#define WIFI_INTERFACE "android.hardware.wifi@1.0::IWifi"
#define WIFI_INSTANCE WIFI_INTERFACE "/default"
#define WIFI_CHIP "android.hardware.wifi@1.0::IWifiChip"
#define WIFI_IFACE "android.hardware.wifi@1.0::IWifiIface"

/* IWifi.hal transaction order, shared by the 1.0 through 1.5 implementations. */
enum { WIFI_IS_STARTED = 2, WIFI_START = 3, WIFI_STOP = 4, WIFI_CHIP_IDS = 5, WIFI_GET_CHIP = 6 };
enum { CHIP_GET_MODES = 4, CHIP_CONFIGURE = 5, CHIP_CREATE_STA = 22, IFACE_GET_NAME = 2 };
enum { WIFI_IFACE_STA = 0 };

struct wifi_status {
    guint32 code;
    GBinderHidlString description;
};

struct chip_mode {
    guint32 id;
    GBinderHidlVec combinations;
};

struct combination {
    GBinderHidlVec limits;
};

struct combination_limit {
    GBinderHidlVec types;
    guint32 max_ifaces;
};

static GBinderRemoteReply *call_request(GBinderClient *client, guint request,
    GBinderLocalRequest *arguments, GBinderReader *reader)
{
    int transport = -1;
    gint32 exception = -1;
    GBinderRemoteReply *reply = gbinder_client_transact_sync_reply(client, request, arguments, &transport);

    if (reply && transport == 0) {
        gbinder_remote_reply_init_reader(reply, reader);
        if (gbinder_reader_read_int32(reader, &exception) && exception == 0)
            return reply;
    }
    g_printerr("marble_wifi_hidl_transport=blocked|request=%u|transport=%d|exception=%d\n",
               request, transport, exception);
    gbinder_remote_reply_unref(reply);
    return NULL;
}

static GBinderRemoteReply *call(GBinderClient *client, guint request, GBinderReader *reader)
{
    return call_request(client, request, NULL, reader);
}

static GBinderRemoteReply *call_uint32(GBinderClient *client, guint code, guint32 value,
    GBinderReader *reader)
{
    GBinderLocalRequest *request = gbinder_client_new_request(client);
    gbinder_local_request_append_int32(request, (gint32)value);
    GBinderRemoteReply *reply = call_request(client, code, request, reader);
    gbinder_local_request_unref(request);
    return reply;
}

static int read_status(GBinderReader *reader)
{
    const struct wifi_status *status = gbinder_reader_read_hidl_struct(reader, struct wifi_status);

    if (!status || (status->description.data.str && !gbinder_reader_skip_buffer(reader)))
        return -1;
    return (int)status->code;
}

static gboolean is_started(GBinderClient *client, gboolean *started)
{
    GBinderReader reader;
    GBinderRemoteReply *reply = call(client, WIFI_IS_STARTED, &reader);
    gboolean ok = reply && gbinder_reader_read_bool(&reader, started);

    gbinder_remote_reply_unref(reply);
    return ok;
}

static int change_state(GBinderClient *client, guint request)
{
    GBinderReader reader;
    GBinderRemoteReply *reply = call(client, request, &reader);
    int status = reply ? read_status(&reader) : -1;

    gbinder_remote_reply_unref(reply);
    g_print("marble_wifi_hidl_%s|status=%d\n", request == WIFI_START ? "start" : "stop", status);
    return status;
}

static gboolean chips_available(GBinderClient *client, guint32 *first_id)
{
    GBinderReader reader;
    GBinderRemoteReply *reply = call(client, WIFI_CHIP_IDS, &reader);
    int status = reply ? read_status(&reader) : -1;
    gsize chips = 0;
    const guint32 *ids = status == 0 ? gbinder_reader_read_hidl_type_vec(&reader, guint32, &chips) : NULL;
    gboolean ok = ids && chips > 0;

    if (ok)
        *first_id = ids[0];
    g_print("marble_wifi_hidl_chips|status=%d|count=%zu\n", status, (size_t)chips);
    gbinder_remote_reply_unref(reply);
    return ok;
}

static gboolean supports_sta(GBinderReader *reader, const struct chip_mode *mode)
{
    if (!mode->combinations.count)
        return FALSE;
    GBinderBuffer *combinations = gbinder_reader_read_buffer(reader);
    if (!combinations || combinations->size != mode->combinations.count * sizeof(struct combination)) {
        gbinder_buffer_free(combinations);
        return FALSE;
    }
    const struct combination *combination = combinations->data;
    gboolean sta = FALSE;
    for (guint32 i = 0; i < mode->combinations.count; i++) {
        if (!combination[i].limits.count)
            continue;
        GBinderBuffer *limits = gbinder_reader_read_buffer(reader);
        if (!limits || limits->size != combination[i].limits.count * sizeof(struct combination_limit)) {
            gbinder_buffer_free(limits);
            break;
        }
        const struct combination_limit *limit = limits->data;
        for (guint32 j = 0; j < combination[i].limits.count; j++) {
            if (!limit[j].types.count)
                continue;
            GBinderBuffer *types = gbinder_reader_read_buffer(reader);
            if (types && types->size == limit[j].types.count * sizeof(guint32)) {
                const guint32 *type = types->data;
                for (guint32 k = 0; k < limit[j].types.count; k++)
                    sta |= limit[j].max_ifaces > 0 && type[k] == WIFI_IFACE_STA;
            }
            gbinder_buffer_free(types);
        }
        gbinder_buffer_free(limits);
    }
    gbinder_buffer_free(combinations);
    return sta;
}

static gboolean configure_sta_mode(GBinderClient *chip)
{
    GBinderReader reader;
    GBinderRemoteReply *reply = call(chip, CHIP_GET_MODES, &reader);
    gsize count = 0;
    const struct chip_mode *modes = reply && read_status(&reader) == 0 ?
        gbinder_reader_read_hidl_type_vec(&reader, struct chip_mode, &count) : NULL;
    gboolean found = FALSE;
    guint32 mode_id = 0;
    for (gsize i = 0; modes && i < count && !found; i++) {
        found = supports_sta(&reader, &modes[i]);
        mode_id = modes[i].id;
    }
    gbinder_remote_reply_unref(reply);
    if (!found)
        return FALSE;
    reply = call_uint32(chip, CHIP_CONFIGURE, mode_id, &reader);
    int status = reply ? read_status(&reader) : -1;
    gbinder_remote_reply_unref(reply);
    g_print("marble_wifi_hidl_sta_mode|id=%u|status=%d\n", mode_id, status);
    return status == 0;
}

static gboolean create_station(GBinderClient *wifi, guint32 chip_id)
{
    GBinderReader reader;
    GBinderRemoteReply *reply = call_uint32(wifi, WIFI_GET_CHIP, chip_id, &reader);
    GBinderRemoteObject *object = reply && read_status(&reader) == 0 ? gbinder_reader_read_object(&reader) : NULL;
    gbinder_remote_reply_unref(reply);
    if (!object)
        return FALSE;
    GBinderClient *chip = gbinder_client_new(object, WIFI_CHIP);
    gbinder_remote_object_unref(object);
    if (!configure_sta_mode(chip)) {
        gbinder_client_unref(chip);
        return FALSE;
    }
    reply = call(chip, CHIP_CREATE_STA, &reader);
    int status = reply ? read_status(&reader) : -1;
    object = status == 0 ? gbinder_reader_read_object(&reader) : NULL;
    gbinder_remote_reply_unref(reply);
    gbinder_client_unref(chip);
    g_print("marble_wifi_hidl_create_sta|status=%d\n", status);
    if (!object)
        return FALSE;
    GBinderClient *iface = gbinder_client_new(object, WIFI_IFACE);
    gbinder_remote_object_unref(object);
    reply = call(iface, IFACE_GET_NAME, &reader);
    const char *name = reply && read_status(&reader) == 0 ? gbinder_reader_read_hidl_string_c(&reader) : NULL;
    gboolean ok = name && !g_strcmp0(name, "wlan0");
    if (ok)
        g_print("marble_wifi_hidl_sta=ready|iface=wlan0\n");
    gbinder_remote_reply_unref(reply);
    gbinder_client_unref(iface);
    return ok;
}

struct marble_wifi_hal {
    GBinderServiceManager *manager;
    GBinderClient *client;
    gboolean enabled;
};

MarbleWifiHal *marble_wifi_hal_new(void)
{
    MarbleWifiHal *hal = g_new0(MarbleWifiHal, 1);
    int status = -1;
    hal->manager = gbinder_servicemanager_new("/dev/hwbinder");
    if (!hal->manager)
        goto fail;
    GBinderRemoteObject *remote = gbinder_servicemanager_get_service_sync(
        hal->manager, WIFI_INSTANCE, &status);
    if (!remote || status) {
        goto fail;
    }
    /* get_service_sync() autoreleases this object on the main context.
     * The client retains its own reference; the caller must not unref it. */
    hal->client = gbinder_client_new(remote, WIFI_INTERFACE);
    gboolean started = FALSE;
    if (!hal->client || !is_started(hal->client, &started) || started)
        goto fail;
    return hal;
fail:
    g_printerr("marble_wifi_hal_client=blocked|reason=endpoint-or-existing-owner\n");
    marble_wifi_hal_free(hal);
    return NULL;
}

gboolean marble_wifi_hal_set_enabled(MarbleWifiHal *hal, gboolean enabled)
{
    if (hal->enabled == enabled)
        return TRUE;
    gboolean started = FALSE;
    if (!enabled) {
        gboolean ok = change_state(hal->client, WIFI_STOP) == 0 &&
            is_started(hal->client, &started) && !started;
        if (ok)
            hal->enabled = FALSE;
        return ok;
    }
    guint32 chip_id = 0;
    gboolean ok = change_state(hal->client, WIFI_START) == 0 &&
        is_started(hal->client, &started) && started &&
        chips_available(hal->client, &chip_id) &&
        create_station(hal->client, chip_id);
    if (ok) {
        hal->enabled = TRUE;
    } else {
        change_state(hal->client, WIFI_STOP);
    }
    return ok;
}

void marble_wifi_hal_free(MarbleWifiHal *hal)
{
    if (!hal)
        return;
    if (hal->enabled)
        marble_wifi_hal_set_enabled(hal, FALSE);
    gbinder_client_unref(hal->client);
    gbinder_servicemanager_unref(hal->manager);
    g_free(hal);
}
