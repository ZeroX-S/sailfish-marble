#include <errno.h>
#include <gbinder.h>
#include <glib-unix.h>
#include <signal.h>
#include <stdio.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

#include "gbinder_ipc.h"

#define MANAGER_1_0 "android.hidl.manager@1.0::IServiceManager"
#define MANAGER_1_1 "android.hidl.manager@1.1::IServiceManager"
#define MANAGER_1_2 "android.hidl.manager@1.2::IServiceManager"
#define HCI_1_0 "android.hardware.bluetooth@1.0::IBluetoothHci"
#define HCI_1_1 "android.hardware.bluetooth@1.1::IBluetoothHci"

static const char *const manager_ifaces[] = {MANAGER_1_2, MANAGER_1_1, MANAGER_1_0, NULL};

enum hidl_manager_transaction {
    HIDL_GET = 1,
    HIDL_GET_TRANSPORT = 3,
    HIDL_LIST = 4,
    HIDL_LIST_BY_INTERFACE = 5,
    HIDL_ADD_WITH_CHAIN = 12,
    HIDL_LIST_MANIFEST_BY_INTERFACE = 13,
};

struct registry {
    GBinderRemoteObject *hci;
    gboolean accepts_1_1;
    gulong death_handler;
};

int marble_claim_hidl_context(GBinderLocalObject *object);

static gboolean supported_hci(const char *iface)
{
    return g_strcmp0(iface, HCI_1_0) == 0 || g_strcmp0(iface, HCI_1_1) == 0;
}

static gboolean has_hci(const struct registry *registry, const char *iface)
{
    return registry->hci && (g_strcmp0(iface, HCI_1_0) == 0 ||
        (registry->accepts_1_1 && g_strcmp0(iface, HCI_1_1) == 0));
}

static void clear_hci(struct registry *registry)
{
    if (registry->hci) {
        gbinder_remote_object_remove_handler(registry->hci, registry->death_handler);
        gbinder_remote_object_unref(registry->hci);
        registry->hci = NULL;
    }
}

static void hci_died(GBinderRemoteObject *object, void *data)
{
    struct registry *registry = data;
    if (registry->hci == object) {
        clear_hci(registry);
        g_print("marble_hwbinder_hci=removed\n");
    }
}

static gboolean add_hci(GBinderReader *reader, struct registry *registry)
{
    const char *instance = gbinder_reader_read_hidl_string_c(reader);
    GBinderRemoteObject *hci = gbinder_reader_read_object(reader);
    char **ifaces = hci ? gbinder_reader_read_hidl_string_vec(reader) : NULL;
    gboolean registered = FALSE;

    if (!registry->hci && g_strcmp0(instance, "default") == 0 && ifaces &&
            supported_hci(ifaces[0]) && g_strv_contains((const char *const *)ifaces, HCI_1_0) &&
            gbinder_reader_at_end(reader)) {
        registry->hci = gbinder_remote_object_ref(hci);
        registry->accepts_1_1 = g_strcmp0(ifaces[0], HCI_1_1) == 0;
        registry->death_handler = gbinder_remote_object_add_death_handler(hci, hci_died, registry);
        registered = TRUE;
        g_print("marble_hwbinder_hci=registered|iface=%s|instance=default\n", ifaces[0]);
    }

    g_strfreev(ifaces);
    gbinder_remote_object_unref(hci);
    return registered;
}

static GBinderLocalReply *on_transaction(GBinderLocalObject *manager, GBinderRemoteRequest *request,
    guint code, guint flags, int *status, void *data)
{
    struct registry *registry = data;
    const char *version = gbinder_remote_request_interface(request);
    GBinderReader reader;
    GBinderLocalReply *reply;
    GBinderWriter writer;

    (void)flags;
    if (gbinder_remote_request_sender_euid(request) != 0) {
        *status = -EACCES;
        return NULL;
    }
    if (g_strcmp0(version, code < HIDL_ADD_WITH_CHAIN ? MANAGER_1_0 : MANAGER_1_2) != 0) {
        *status = -EBADMSG;
        return NULL;
    }

    gbinder_remote_request_init_reader(request, &reader);
    reply = gbinder_local_object_new_reply(manager);
    gbinder_local_reply_init_writer(reply, &writer);
    gbinder_writer_append_int32(&writer, GBINDER_STATUS_OK);

    switch (code) {
    case HIDL_GET:
    case HIDL_GET_TRANSPORT: {
        const char *iface = gbinder_reader_read_hidl_string_c(&reader);
        const char *name = gbinder_reader_read_hidl_string_c(&reader);
        gboolean allowed = g_strcmp0(name, "default") == 0 && gbinder_reader_at_end(&reader);

        if (code == HIDL_GET) {
            if (allowed && iface && g_strv_contains(manager_ifaces, iface))
                gbinder_writer_append_local_object(&writer, manager);
            else
                gbinder_writer_append_remote_object(&writer, allowed && has_hci(registry, iface)
                    ? registry->hci : NULL);
        } else {
            gboolean declared = supported_hci(iface) || (iface && g_strv_contains(manager_ifaces, iface));
            gbinder_writer_append_int8(&writer, allowed && declared ? 1 : 0);
        }
        break;
    }
    case HIDL_LIST: {
        const char *entries[] = {HCI_1_0 "/default", HCI_1_1 "/default"};
        gbinder_writer_append_hidl_string_vec(&writer, entries,
            registry->hci ? (registry->accepts_1_1 ? 2 : 1) : 0);
        break;
    }
    case HIDL_LIST_BY_INTERFACE:
    case HIDL_LIST_MANIFEST_BY_INTERFACE: {
        const char *iface = gbinder_reader_read_hidl_string_c(&reader);
        const char *instances[] = {"default"};
        gboolean available = code == HIDL_LIST_BY_INTERFACE ? has_hci(registry, iface) : supported_hci(iface);
        gbinder_writer_append_hidl_string_vec(&writer, instances, available ? 1 : 0);
        break;
    }
    case HIDL_ADD_WITH_CHAIN:
        gbinder_writer_append_bool(&writer, add_hci(&reader, registry));
        break;
    default:
        gbinder_local_reply_unref(reply);
        *status = -EOPNOTSUPP;
        return NULL;
    }

    *status = GBINDER_STATUS_OK;
    return reply;
}

static gboolean stop_registry(void *data)
{
    g_main_loop_quit(data);
    return G_SOURCE_CONTINUE;
}

int main(int argc, char **argv)
{
    struct stat node;
    if (argc != 2 || geteuid() != 0 || lstat(argv[1], &node) < 0 ||
            !S_ISCHR(node.st_mode) || node.st_uid != 0 || (node.st_mode & 0077)) {
        fputs("expected a root-owned, private hwbinder device\n", stderr);
        return 2;
    }

    struct registry registry = {0};
    GBinderIpc *ipc = gbinder_ipc_new(argv[1], "hidl");
    if (!ipc)
        return 1;
    GBinderLocalObject *manager = gbinder_local_object_new(ipc, manager_ifaces, on_transaction, &registry);
    int result = 1;
    if (manager) {
        if (marble_claim_hidl_context(manager) < 0) {
            perror("claim Binder context");
        } else {
            GMainLoop *loop = g_main_loop_new(NULL, FALSE);
            guint term = g_unix_signal_add(SIGTERM, stop_registry, loop);
            guint intr = g_unix_signal_add(SIGINT, stop_registry, loop);
            g_print("marble_hwbinder_registry=ready\n");
            g_main_loop_run(loop);
            g_source_remove(term);
            g_source_remove(intr);
            g_main_loop_unref(loop);
            result = 0;
        }
        clear_hci(&registry);
        gbinder_local_object_drop(manager);
    }
    gbinder_ipc_unref(ipc);
    return result;
}
