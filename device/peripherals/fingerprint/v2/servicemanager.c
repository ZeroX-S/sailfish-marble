#include <errno.h>
#include <fcntl.h>
#define READY "/run/marble-fingerprint/gatekeeper-ready"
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

#define GATE "android.hardware.gatekeeper.IGatekeeper"
static const char *const interfaces[] = {
    FINGER, GATE,
#ifdef MARBLE_KEYMINT
    "android.hardware.security.keymint.IKeyMintDevice",
    "android.hardware.security.secureclock.ISecureClock",
    "android.hardware.security.sharedsecret.ISharedSecret",
#endif
};
static GBinderRemoteObject *services[G_N_ELEMENTS(interfaces)];
enum { GATEKEEPER = 1 };

static int lookup(const char *name, gboolean instance)
{
    if (name) for (unsigned i = 0; i < G_N_ELEMENTS(interfaces); i++) {
        const size_t length = strlen(interfaces[i]);
        if (g_str_has_prefix(name, interfaces[i]) &&
            !strcmp(name + length, instance ? "/default" : "")) return i;
    }
    return -1;
}

static void lost(GBinderRemoteObject *object, void *unused)
{
    (void)unused;
    for (unsigned i = 0; i < G_N_ELEMENTS(services); i++) if (object == services[i]) {
        if (i == GATEKEEPER) unlink(READY);
        services[i] = NULL;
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
    int index = lookup(name, TRUE);
    gboolean match = index >= 0;
    GBinderRemoteObject *found = match ? services[index] : NULL;
    if (code >= 1 && code <= 3 && match)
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
        if (!match || uid != (index == GATEKEEPER ? 0u : 1000u) || !obj || services[index] ||
            !gbinder_reader_read_int32(&in, &isolated) || !gbinder_reader_read_int32(&in, &priority) ||
            !gbinder_reader_at_end(&in)) {
            gbinder_remote_object_unref(obj);
            *status = -EPERM;
            break;
        }
        if (index == GATEKEEPER) {
            int fd = open(READY, O_CREAT | O_EXCL | O_NOFOLLOW | O_WRONLY, 0400);
            if (fd < 0) { gbinder_remote_object_unref(obj); *status = -errno; break; }
            close(fd);
        }
        services[index] = obj;
        gbinder_remote_object_add_death_handler(obj, lost, NULL);
        printf("registered %s\n", name);
        break;
    }
    case 5: {
        guint count = 0;
        for (unsigned i = 0; i < G_N_ELEMENTS(services); i++) count += !!services[i];
        gbinder_writer_append_int32(&w, count);
        for (unsigned i = 0; i < G_N_ELEMENTS(services); i++) if (services[i]) {
            char *instance = g_strconcat(interfaces[i], "/default", NULL);
            gbinder_writer_append_string16(&w, instance);
            g_free(instance);
        }
        break;
    }
    case 8: gbinder_writer_append_bool(&w, match); break;
    case 9:
        match = lookup(name, FALSE) >= 0;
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
