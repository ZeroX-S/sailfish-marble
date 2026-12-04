#include <errno.h>
#include <gbinder.h>
#include "gbinder_ipc.h"
#include <stdio.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/vfs.h>
#include <unistd.h>

#define MANAGER "android.os.IServiceManager"
#define FINGER "android.hardware.biometrics.fingerprint.IFingerprint"
#define INSTANCE FINGER "/default"
#define BINDERFS_MAGIC 0x6c6f6f70
int marble_claim_hidl_context(GBinderLocalObject *);

static GBinderRemoteObject *service;
static void lost(GBinderRemoteObject *object, void *unused)
{
    (void)unused;
    if (object == service) {
        service = NULL;
        gbinder_remote_object_unref(object);
        puts("fingerprint service disconnected");
    }
}

static GBinderLocalReply *dispatch(GBinderLocalObject *self, GBinderRemoteRequest *req,
    guint code, guint flags, int *status, void *unused)
{
    (void)flags;
    (void)unused;
    uid_t uid = gbinder_remote_request_sender_euid(req);
    *status = -EACCES;
    if ((uid != 0 && uid != 1000) || g_strcmp0(gbinder_remote_request_interface(req), MANAGER)) return NULL;
    GBinderReader in;
    gbinder_remote_request_init_reader(req, &in);
    GBinderLocalReply *reply = gbinder_local_object_new_reply(self);
    GBinderWriter w;
    gbinder_local_reply_init_writer(reply, &w);
    gbinder_writer_append_int32(&w, 0); /* binder::Status::EX_NONE */
    char *name = code == 5 ? NULL : gbinder_reader_read_string16(&in);
    gboolean match = !g_strcmp0(name, INSTANCE);
    GBinderRemoteObject *found = match ? service : NULL;
    if (code >= 1 && code <= 3 && name &&
        (match || !strcmp(name, "android.hardware.gatekeeper.IGatekeeper/default")))
        printf("lookup %s code=%u uid=%u present=%d\n", name, code, (unsigned)uid, found != NULL);
    *status = 0;
    switch (code) {
    case 1: /* legacy getService */
        gbinder_writer_append_remote_object(&w, found);
        break;
    case 2: /* getService2 */
    case 3: { /* checkService, Android 15 Service union */
        GBinderWriter metadata;
        gbinder_writer_append_int32(&w, 1);
        gbinder_writer_append_int32(&w, 0);
        gbinder_writer_start_parcelable(&w, &metadata);
        gbinder_writer_append_remote_object(&metadata, found);
        gbinder_writer_append_bool(&metadata, FALSE);
        gbinder_writer_finish_parcelable(&metadata);
        break;
    }
    case 4: { /* addService */
        GBinderRemoteObject *obj = gbinder_reader_read_object(&in);
        gint32 isolated, priority;
        if (!match || uid != 1000 || !obj || service ||
            !gbinder_reader_read_int32(&in, &isolated) || !gbinder_reader_read_int32(&in, &priority) ||
            !gbinder_reader_at_end(&in)) {
            gbinder_remote_object_unref(obj);
            *status = -EPERM;
            break;
        }
        service = obj;
        gbinder_remote_object_add_death_handler(obj, lost, NULL);
        puts("registered " INSTANCE);
        break;
    }
    case 5:
        gbinder_writer_append_int32(&w, service ? 1 : 0);
        if (service) gbinder_writer_append_string16(&w, INSTANCE);
        break;
    case 8: gbinder_writer_append_bool(&w, match); break;
    case 9:
        match = !g_strcmp0(name, FINGER);
        gbinder_writer_append_int32(&w, match ? 1 : 0);
        if (match) gbinder_writer_append_string16(&w, "default");
        break;
    default:
        *status = -ENOSYS;
    }
    g_free(name);
    if (*status) {
        gbinder_local_reply_unref(reply);
        return NULL;
    }
    return reply;
}

int main(int argc, char **argv)
{
    struct stat st;
    struct statfs fs;
    if (argc != 2 || lstat(argv[1], &st) || !S_ISCHR(st.st_mode) ||
        statfs(argv[1], &fs) || fs.f_type != BINDERFS_MAGIC || (st.st_mode & 0077))
        return 2;
    setvbuf(stdout, NULL, _IOLBF, 0);
    GBinderIpc *ipc = gbinder_ipc_new(argv[1], "aidl3");
    const char *ifaces[] = { MANAGER, NULL };
    if (!ipc) return 1;
    GBinderLocalObject *manager = gbinder_local_object_new(ipc, ifaces, dispatch, NULL);
    if (!manager || marble_claim_hidl_context(manager) < 0) { perror("binder context"); return 1; }
    puts("private fingerprint registry ready");
    g_main_loop_run(g_main_loop_new(NULL, FALSE));
    return 0;
}
