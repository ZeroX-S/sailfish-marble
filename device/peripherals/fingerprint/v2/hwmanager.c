#include <gbinder.h>
#include "gbinder_ipc.h"
#include <errno.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

#define M1 "android.hidl.manager@1.0::IServiceManager"
#define M2 "android.hidl.manager@1.2::IServiceManager"
#define GK "android.hardware.gatekeeper@1.0::IGatekeeper"
static const char *const interfaces[] = {M2, "android.hidl.manager@1.1::IServiceManager", M1, NULL};
int marble_claim_hidl_context(GBinderLocalObject *);
#define FX "vendor.xiaomi.hardware.fx.tunnel@1.0::IMiFxTunnel"
static GBinderRemoteObject *services[2];
static int index_of(const char *name)
{
    return !g_strcmp0(name, GK) ? 0 : !g_strcmp0(name, FX) ? 1 : -1;
}

static void gone(GBinderRemoteObject *peer, void *unused)
{
    (void)unused;
    for (unsigned i = 0; i < 2; i++) {
        if (peer == services[i]) { services[i] = NULL; gbinder_remote_object_unref(peer); break; }
    }
}

static GBinderLocalReply *dispatch(GBinderLocalObject *self, GBinderRemoteRequest *request,
    guint code, guint flags, int *status, void *unused)
{
    (void)flags; (void)unused;
    uid_t uid = gbinder_remote_request_sender_euid(request);
    *status = -EACCES;
    if ((uid != 0 && uid != 1000) || g_strcmp0(gbinder_remote_request_interface(request),
        code >= 12 ? M2 : M1)) return NULL;
    if (code != 1) fprintf(stderr, "HIDL registry request code=%u uid=%u\n", code, (unsigned)uid);
    GBinderReader r;
    gbinder_remote_request_init_reader(request, &r);
    GBinderLocalReply *reply = gbinder_local_object_new_reply(self);
    GBinderWriter w;
    gbinder_local_reply_init_writer(reply, &w);
    gbinder_writer_append_int32(&w, 0);
    const char *s = gbinder_reader_read_hidl_string_c(&r);
    if (code == 12) {
        GBinderRemoteObject *obj = gbinder_reader_read_object(&r);
        char **chain = gbinder_reader_read_hidl_string_vec(&r);
        int index = chain ? index_of(chain[0]) : -1;
        gboolean allowed = uid == 1000 && index >= 0 && !services[index] && obj && !g_strcmp0(s, "default") &&
            gbinder_reader_at_end(&r);
        if (allowed) {
            services[index] = gbinder_remote_object_ref(obj);
            gbinder_remote_object_add_death_handler(obj, gone, NULL);
            fprintf(stderr, "registered %s/default\n", chain[0]);
        }
        g_strfreev(chain);
        gbinder_remote_object_unref(obj);
        gbinder_writer_append_bool(&w, allowed);
    } else if (code == 1 || code == 3) {
        gboolean def = !g_strcmp0(gbinder_reader_read_hidl_string_c(&r), "default");
        gboolean manager = s && g_strv_contains(interfaces, s);
        int index = index_of(s);
        if (code == 3) gbinder_writer_append_int8(&w, def && (manager || index >= 0));
        else if (def && manager) gbinder_writer_append_local_object(&w, self);
        else gbinder_writer_append_remote_object(&w, def && index >= 0 ? services[index] : NULL);
    } else if (code != 8) {
        gbinder_local_reply_unref(reply);
        *status = -ENOSYS;
        return NULL;
    }
    *status = 0;
    return reply;
}

int main(int argc, char **argv)
{
    if (argc != 2 || geteuid()) return 2;
    GBinderIpc *ipc = gbinder_ipc_new(argv[1], "hidl");
    if (!ipc) return 1;
    GBinderLocalObject *self = gbinder_local_object_new(ipc, interfaces, dispatch, NULL);
    if (!self || marble_claim_hidl_context(self) < 0) return 1;
    fputs("private HIDL registry ready\n", stderr);
    g_main_loop_run(g_main_loop_new(NULL, FALSE));
    return 1;
}
