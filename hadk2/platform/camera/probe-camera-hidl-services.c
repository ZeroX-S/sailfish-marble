#include <errno.h>
#include <gbinder.h>
#include <glib-unix.h>
#include <signal.h>
#include <stdio.h>
#include <sys/stat.h>
#include <unistd.h>
#include "gbinder_ipc.h"

#define MANAGER10 "android.hidl.manager@1.0::IServiceManager"
#define MANAGER11 "android.hidl.manager@1.1::IServiceManager"
#define MANAGER12 "android.hidl.manager@1.2::IServiceManager"
#define CAMERA24 "android.hardware.camera.provider@2.4::ICameraProvider"
#define CAMERA25 "android.hardware.camera.provider@2.5::ICameraProvider"
#define CAMERA26 "android.hardware.camera.provider@2.6::ICameraProvider"
#define CAMERA27 "android.hardware.camera.provider@2.7::ICameraProvider"
#define MAPPER "android.hardware.graphics.mapper@4.0::IMapper"
#define QTI_MAPPER "vendor.qti.hardware.display.mapper@4.0::IQtiMapper"
#define ALLOCATOR "android.hardware.graphics.allocator@4.0::IAllocator"
#define QTI_ALLOCATOR "vendor.qti.hardware.display.allocator@4.0::IQtiAllocator"

/* This registry owns only its private BinderFS device and the camera trial's declared instances. */
static const char *const interfaces[] = {MANAGER12, MANAGER11, MANAGER10, NULL};

struct entry {
    const char *ifaces[5];
    const char *instance;
    unsigned int transport;
    GBinderRemoteObject *remote;
    gulong death;
};

static struct entry entries[] = {
    {{CAMERA27, CAMERA26, CAMERA25, CAMERA24, NULL}, "legacy/1", 1, NULL, 0},
    {{ALLOCATOR, NULL}, "default", 1, NULL, 0},
    {{QTI_ALLOCATOR, NULL}, "default", 1, NULL, 0},
    {{MAPPER, NULL}, "default", 2, NULL, 0},
    {{QTI_MAPPER, NULL}, "default", 2, NULL, 0},
    {{"vendor.xiaomi.hardware.campostproc@1.0::IMiPostProcService", NULL}, "default", 1, NULL, 0},
    {{"vendor.xiaomi.hardware.bgservice@1.0::IBGService", NULL}, "default", 1, NULL, 0},
    {{"vendor.xiaomi.hardware.quickcamera@1.0::IQuickCameraService", NULL}, "default", 1, NULL, 0},
    {{"vendor.qti.hardware.camera.postproc@1.0::IPostProcService", NULL}, "camerapostprocservice", 1, NULL, 0},
    {{"vendor.qti.hardware.camera.aon@1.0::IAONService", NULL}, "aoncameraservice", 1, NULL, 0},
};

enum { GET = 1, GET_TRANSPORT = 3, LIST = 4, LIST_BY_INTERFACE = 5,
       ADD_WITH_CHAIN = 12, LIST_MANIFEST_BY_INTERFACE = 13 };

int marble_claim_hidl_context(GBinderLocalObject *object);

static struct entry *find_entry(const char *iface, const char *instance)
{
    if (iface) {
        for (unsigned int i = 0; i < G_N_ELEMENTS(entries); ++i) {
            struct entry *entry = &entries[i];
            if ((!instance || g_strcmp0(entry->instance, instance) == 0) &&
                    g_strv_contains(entry->ifaces, iface)) return entry;
        }
    }
    return NULL;
}

static void clear(struct entry *entry)
{
    if (entry->remote) {
        gbinder_remote_object_remove_handler(entry->remote, entry->death);
        gbinder_remote_object_unref(entry->remote);
        entry->remote = NULL;
    }
}

static void died(GBinderRemoteObject *remote, void *data)
{
    struct entry *entry = data;
    if (entry->remote == remote) clear(entry);
}

static gboolean add_service(GBinderReader *reader)
{
    const char *instance = gbinder_reader_read_hidl_string_c(reader);
    GBinderRemoteObject *remote = gbinder_reader_read_object(reader);
    char **ifaces = remote ? gbinder_reader_read_hidl_string_vec(reader) : NULL;
    struct entry *entry = instance && ifaces ? find_entry(ifaces[0], instance) : NULL;
    gboolean added = FALSE;
    if (entry && entry->transport == 1 && !entry->remote && gbinder_reader_at_end(reader)) {
        entry->remote = gbinder_remote_object_ref(remote);
        entry->death = gbinder_remote_object_add_death_handler(remote, died, entry);
        added = TRUE;
        if (entry == &entries[0]) g_print("marble_hwbinder_provider=registered|iface=%s\n", ifaces[0]);
        if (entry == &entries[1] || entry == &entries[2]) g_print("marble_hwbinder_allocator=registered|iface=%s\n", ifaces[0]);
        for (unsigned int i = 0; ifaces[i]; ++i) {
            struct entry *alias = find_entry(ifaces[i], instance);
            if (alias && alias != entry && alias->transport == 1 && !alias->remote) {
                alias->remote = gbinder_remote_object_ref(remote);
                alias->death = gbinder_remote_object_add_death_handler(remote, died, alias);
            }
            g_print("marble_camera_hidl_interface=%s/%s\n", ifaces[i], instance);
        }
    }
    g_strfreev(ifaces);
    gbinder_remote_object_unref(remote);
    return added;
}

static GBinderLocalReply *transact(GBinderLocalObject *object, GBinderRemoteRequest *request,
    guint code, guint flags, int *status, void *arg)
{
    (void)flags;
    (void)arg;
    const char *iface = gbinder_remote_request_interface(request);
    if (gbinder_remote_request_sender_euid(request) != 0 ||
            g_strcmp0(iface, code < ADD_WITH_CHAIN ? MANAGER10 : MANAGER12)) {
        *status = -EACCES;
        return NULL;
    }
    GBinderReader reader;
    gbinder_remote_request_init_reader(request, &reader);
    GBinderLocalReply *reply = gbinder_local_object_new_reply(object);
    GBinderWriter writer;
    gbinder_local_reply_init_writer(reply, &writer);
    gbinder_writer_append_int32(&writer, 0);
    switch (code) {
    case GET:
    case GET_TRANSPORT: {
        const char *target = gbinder_reader_read_hidl_string_c(&reader);
        const char *name = gbinder_reader_read_hidl_string_c(&reader);
        struct entry *entry = name ? find_entry(target, name) : NULL;
        gboolean self = target && g_strcmp0(name, "default") == 0 && g_strv_contains(interfaces, target);
        if (code == GET) {
            if (self) gbinder_writer_append_local_object(&writer, object);
            else gbinder_writer_append_remote_object(&writer, entry ? entry->remote : NULL);
        } else {
            gbinder_writer_append_int8(&writer, entry ? entry->transport : (self ? 1 : 0));
        }
        break;
    }
    case LIST: {
        GPtrArray *names = g_ptr_array_new_with_free_func(g_free);
        for (unsigned int i = 0; i < G_N_ELEMENTS(entries); ++i) {
            struct entry *entry = &entries[i];
            if (entry->remote)
                g_ptr_array_add(names, g_strconcat(entry->ifaces[0], "/", entry->instance, NULL));
        }
        gbinder_writer_append_hidl_string_vec(&writer, (const char **)names->pdata, names->len);
        g_ptr_array_unref(names);
        break;
    }
    case LIST_BY_INTERFACE:
    case LIST_MANIFEST_BY_INTERFACE: {
        struct entry *entry = find_entry(gbinder_reader_read_hidl_string_c(&reader), NULL);
        if (entry && (code == LIST_MANIFEST_BY_INTERFACE || entry->remote)) {
            const char *name[] = {entry->instance};
            gbinder_writer_append_hidl_string_vec(&writer, name, 1);
        } else {
            gbinder_writer_append_hidl_string_vec(&writer, NULL, 0);
        }
        break;
    }
    case ADD_WITH_CHAIN:
        gbinder_writer_append_bool(&writer, add_service(&reader));
        break;
    default:
        gbinder_local_reply_unref(reply);
        *status = -EOPNOTSUPP;
        return NULL;
    }
    *status = 0;
    return reply;
}

static gboolean stop(void *data)
{
    g_main_loop_quit(data);
    return G_SOURCE_CONTINUE;
}

int main(int argc, char **argv)
{
    struct stat node;
    if (argc != 2 || geteuid() != 0 || lstat(argv[1], &node) < 0 || !S_ISCHR(node.st_mode) ||
            node.st_uid != 0 || (node.st_mode & 0077)) return 2;
    int result = 1;
    GBinderIpc *ipc = gbinder_ipc_new(argv[1], "hidl");
    if (!ipc) return result;
    GBinderLocalObject *manager = gbinder_local_object_new(ipc, interfaces, transact, NULL);
    if (manager) {
        if (marble_claim_hidl_context(manager) == 0) {
            GMainLoop *loop = g_main_loop_new(NULL, FALSE);
            guint term = g_unix_signal_add(SIGTERM, stop, loop);
            guint intr = g_unix_signal_add(SIGINT, stop, loop);
            g_print("marble_hwbinder_registry=ready\n");
            g_main_loop_run(loop);
            g_source_remove(term);
            g_source_remove(intr);
            g_main_loop_unref(loop);
            result = 0;
        } else {
            perror("claim HIDL Binder context");
        }
        for (unsigned int i = 0; i < G_N_ELEMENTS(entries); ++i) clear(&entries[i]);
        gbinder_local_object_drop(manager);
    }
    gbinder_ipc_unref(ipc);
    return result;
}
