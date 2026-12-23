#include <errno.h>
#include <gbinder.h>
#include <glib-unix.h>
#include <signal.h>
#include <stdio.h>
#include <sys/stat.h>
#include <unistd.h>
#include "gbinder_ipc.h"

#define AIDL_MANAGER "android.os.IServiceManager"

int marble_claim_hidl_context(GBinderLocalObject *object);

static GBinderLocalReply *on_transaction(GBinderLocalObject *object, GBinderRemoteRequest *request,
    guint code, guint flags, int *status, void *arg)
{
    (void)flags;
    (void)arg;
    if (gbinder_remote_request_sender_euid(request) != 0 ||
        g_strcmp0(gbinder_remote_request_interface(request), AIDL_MANAGER) != 0) {
        *status = -EACCES;
        return NULL;
    }

    GBinderReader reader;
    gbinder_remote_request_init_reader(request, &reader);
    char *name = NULL;
    if (code == 1 || code == 2 || code == 3 || code == 4 || code == 8 || code == 9)
        name = gbinder_reader_read_string16(&reader);
    g_print("marble_camera_aidl_request=%u|name=%s\n", code, name ? name : "-");
    g_free(name);
    GBinderLocalReply *reply = gbinder_local_object_new_reply(object);
    if (code == 4) {
        /* The diagnostic registry has no vendor services configured for registration. */
        gbinder_local_reply_append_int32(reply, (guint32)-1);
        gbinder_local_reply_append_string16(reply, "Registration is unavailable");
        gbinder_local_reply_append_int32(reply, 0);
    } else {
        gbinder_local_reply_append_int32(reply, 0);
        switch (code) {
        case 1: /* getService: nullable binder */
            gbinder_local_reply_append_remote_object(reply, NULL);
            break;
        case 2: /* getService2 */
        case 3: /* checkService */
            gbinder_local_reply_append_int32(reply, 1); /* Parcelable present */
            gbinder_local_reply_append_int32(reply, 1); /* nullable accessor variant */
            gbinder_local_reply_append_remote_object(reply, NULL);
            break;
        case 5: /* listServices */
        case 9: /* getDeclaredInstances */
            gbinder_local_reply_append_int32(reply, 0);
            break;
        case 8: /* isDeclared */
            gbinder_local_reply_append_bool(reply, FALSE);
            break;
        default:
            gbinder_local_reply_unref(reply);
            *status = -EOPNOTSUPP;
            return NULL;
        }
    }
    *status = GBINDER_STATUS_OK;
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
    GBinderIpc *ipc = gbinder_ipc_new(argv[1], "aidl3");
    if (!ipc) return 1;
    const char *ifaces[] = {AIDL_MANAGER, NULL};
    GBinderLocalObject *manager = gbinder_local_object_new(ipc, ifaces, on_transaction, NULL);
    int result = 1;
    if (manager) {
        if (marble_claim_hidl_context(manager) == 0) {
            GMainLoop *loop = g_main_loop_new(NULL, FALSE);
            guint term = g_unix_signal_add(SIGTERM, stop, loop);
            guint intr = g_unix_signal_add(SIGINT, stop, loop);
            g_print("marble_camera_aidl_registry=ready\n");
            g_main_loop_run(loop);
            g_source_remove(term);
            g_source_remove(intr);
            g_main_loop_unref(loop);
            result = 0;
        } else {
            perror("claim AIDL Binder context");
        }
        gbinder_local_object_drop(manager);
    }
    gbinder_ipc_unref(ipc);
    return result;
}
