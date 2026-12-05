/* Minimal android.system.net.netd@1.1::INetd/default HIDL service for Marble netmgrd.
 * Sailfish OS manages routes and interfaces via ConnMan/oFono; netmgrd blocks in
 * NetmgrNetdClientInit() waiting for INetd@1.1/default before creating its UNIX
 * connect socket (/dev/socket/netmgr/netmgr_connect_socket) and initializing rmnet_ipa0.
 */
#include <gbinder.h>
#include <glib-unix.h>
#include <errno.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

#define NETD_1_0 "android.system.net.netd@1.0::INetd"
#define NETD_1_1 "android.system.net.netd@1.1::INetd"

enum {
    TX_CREATE_OEM_NETWORK = 1,
    TX_DESTROY_OEM_NETWORK = 2,
    TX_ADD_ROUTE = 3,
    TX_REMOVE_ROUTE = 4,
    TX_ADD_INTERFACE = 5,
    TX_REMOVE_INTERFACE = 6,
    TX_SET_IP_FORWARD = 7,
    TX_SET_FORWARDING_BETWEEN = 8
};

static const char *const netd_chain[] = {
    NETD_1_1,
    NETD_1_0,
    NULL
};

typedef struct {
    guint32 next_id;
} NetdState;

static GBinderLocalReply *handle_netd(GBinderLocalObject *obj,
    GBinderRemoteRequest *req, guint code, guint flags, int *status, gpointer data)
{
    NetdState *st = data;
    const char *iface = gbinder_remote_request_interface(req);
    (void)flags;

    if (g_strcmp0(iface, NETD_1_0) && g_strcmp0(iface, NETD_1_1)) {
        *status = -EBADMSG;
        return NULL;
    }

    GBinderLocalReply *reply = gbinder_local_object_new_reply(obj);
    GBinderWriter writer;
    gbinder_local_reply_init_writer(reply, &writer);
    gbinder_writer_append_int32(&writer, 0); /* HIDL Status OK */

    switch (code) {
    case TX_CREATE_OEM_NETWORK: {
        guint32 id = ++st->next_id;
        if (id == 0 || id > 50)
            id = st->next_id = 1;
        guint64 handle = (((guint64)id) << 32) | 0xcafed00dULL;
        fprintf(stderr, "marble-netd: createOemNetwork -> handle=0x%016llx mark=%u\n",
            (unsigned long long)handle, id);
        fflush(stderr);
        gbinder_writer_append_int64(&writer, (gint64)handle);
        gbinder_writer_append_int32(&writer, (gint32)id);
        gbinder_writer_append_int32(&writer, 0); /* StatusCode::OK */
        *status = 0;
        return reply;
    }
    case TX_DESTROY_OEM_NETWORK:
    case TX_ADD_ROUTE:
    case TX_REMOVE_ROUTE:
    case TX_ADD_INTERFACE:
    case TX_REMOVE_INTERFACE:
    case TX_SET_IP_FORWARD:
    case TX_SET_FORWARDING_BETWEEN:
        fprintf(stderr, "marble-netd: tx=%u (%s) -> OK\n", code, iface);
        fflush(stderr);
        gbinder_writer_append_int32(&writer, 0); /* StatusCode::OK */
        *status = 0;
        return reply;
    default:
        gbinder_local_reply_unref(reply);
        *status = -EBADMSG;
        return NULL;
    }
}

static gboolean on_signal(gpointer data)
{
    g_main_loop_quit((GMainLoop *)data);
    return G_SOURCE_CONTINUE;
}

int main(int argc, char **argv)
{
    const char *dev = (argc >= 2 && argv[1][0]) ? argv[1] : "/dev/hwbinder";
    GBinderServiceManager *hw = gbinder_servicemanager_new2(dev, "hidl", "hidl");
    if (!hw || !gbinder_servicemanager_wait(hw, 10000)) {
        fprintf(stderr, "marble-netd: hwservicemanager unavailable on %s\n", dev);
        if (hw)
            gbinder_servicemanager_unref(hw);
        return 1;
    }

    NetdState state = {0};
    GBinderLocalObject *netd = gbinder_servicemanager_new_local_object2(
        hw, netd_chain, handle_netd, &state);
    if (!netd) {
        fprintf(stderr, "marble-netd: failed to create local object\n");
        gbinder_servicemanager_unref(hw);
        return 1;
    }

    int rc = gbinder_servicemanager_add_service_sync(hw, "default", netd);
    if (rc != 0) {
        fprintf(stderr, "marble-netd: add_service failed rc=%d\n", rc);
        gbinder_local_object_unref(netd);
        gbinder_servicemanager_unref(hw);
        return 1;
    }

    fprintf(stderr, "marble-netd: registered %s/default on %s\n", NETD_1_1, dev);
    fflush(stderr);

    GMainLoop *loop = g_main_loop_new(NULL, FALSE);
    guint term = g_unix_signal_add(SIGTERM, on_signal, loop);
    guint interrupt = g_unix_signal_add(SIGINT, on_signal, loop);
    g_main_loop_run(loop);
    g_source_remove(term);
    g_source_remove(interrupt);

    gbinder_local_object_drop(netd);
    gbinder_servicemanager_unref(hw);
    g_main_loop_unref(loop);
    return 0;
}
