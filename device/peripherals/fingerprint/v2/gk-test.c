#include <gbinder.h>
#include <errno.h>
#include <stddef.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

/* QEMU-only wire oracle. All input values below are synthetic constants. */
#define HIDL "android.hardware.gatekeeper@1.0::IGatekeeper"
#define AIDL "android.hardware.gatekeeper.IGatekeeper"
struct response { gint32 code; guint32 timeout; GBinderHidlVec data; };
static const guint8 handle[58] = {2, 17};
static const guint8 token[69] = {[1]=42, [9]=17, [28]=1, [36]=7, [37]=99};
static const guint8 pw[] = {1, 2, 3};

static gboolean vector(GBinderReader *r, const void *expected, gsize size)
{
    gsize n = 0;
    const void *data = gbinder_reader_read_hidl_byte_vec(r, &n);
    return n == size && (!n || (data && !memcmp(data, expected, n)));
}

static GBinderLocalReply *fixture(GBinderLocalObject *self, GBinderRemoteRequest *req,
    guint code, guint flags, int *status, void *unused)
{
    (void)flags; (void)unused;
    GBinderReader r;
    gbinder_remote_request_init_reader(req, &r);
    guint32 uid;
    guint64 challenge;
    static struct response res;
    memset(&res, 0, sizeof(res));
    *status = -EINVAL;
    if (g_strcmp0(gbinder_remote_request_interface(req), HIDL) ||
        !gbinder_reader_read_uint32(&r, &uid) ) return NULL;
    static guint32 oracle_uid;
    if (!(uid & 0x80000000u)) return NULL;
    if (!oracle_uid && code == 1) oracle_uid = uid;
    if (uid != oracle_uid) {
        if (code == 1) {
            if (!vector(&r, NULL, 0) || !vector(&r, NULL, 0)) return NULL;
            gsize n = 0;
            if (!gbinder_reader_read_hidl_byte_vec(&r, &n) || !n) return NULL;
            res.data.data.ptr = handle; res.data.count = sizeof(handle);
            fputs("fpslave HIDL enroll request decoded\n", stderr);
        } else if (code == 2) {
            gsize n = 0;
            if (!gbinder_reader_read_uint64(&r, &challenge) || !vector(&r, handle, sizeof(handle)) ||
                !gbinder_reader_read_hidl_byte_vec(&r, &n) || !n) return NULL;
            /* A format-only vector for the Xiaomi fixture. It has no valid MAC. */
            static guint8 wire[sizeof(token)];
            memcpy(wire, token, sizeof(wire));
            memcpy(wire+1, &challenge, sizeof(challenge));
            res.data.data.ptr = wire; res.data.count = sizeof(wire);
            fputs("fpslave HIDL verify request decoded\n", stderr);
        } else if (code == 3) {
            fputs("fpslave HIDL deleteUser request decoded\n", stderr);
        } else return NULL;
    } else if (code == 1) {
        if (!vector(&r, NULL, 0) || !vector(&r, NULL, 0) || !vector(&r, pw, sizeof(pw))) return NULL;
        res.data.data.ptr = handle; res.data.count = sizeof(handle);
    } else if (code == 2) {
        if (!gbinder_reader_read_uint64(&r, &challenge) || !vector(&r, handle, sizeof(handle)) ||
            !vector(&r, pw, sizeof(pw))) return NULL;
        if (challenge == 42) { res.data.data.ptr = token; res.data.count = sizeof(token); }
        else if (challenge == 43) { res.code = -2; res.timeout = 1300; }
        else res.code = -1;
    } else if (code != 3) return NULL;
    if (!gbinder_reader_at_end(&r)) return NULL;
    GBinderLocalReply *reply = gbinder_local_object_new_reply(self);
    GBinderWriter w;
    gbinder_local_reply_init_writer(reply, &w);
    gbinder_writer_append_int32(&w, 0);
    GBinderParent parent = {gbinder_writer_append_buffer_object(&w, &res, sizeof(res)), offsetof(struct response, data)};
    gbinder_writer_append_buffer_object_with_parent(&w, res.data.data.ptr, res.data.count, &parent);
    *status = 0;
    return reply;
}

static gboolean test(GBinderClient *client, unsigned op, guint64 challenge)
{
    GBinderLocalRequest *request = gbinder_client_new_request(client);
    GBinderWriter w;
    gbinder_local_request_init_writer(request, &w);
    gbinder_writer_append_int32(&w, 71005);
    if (op == 3) {
        gbinder_writer_append_int32(&w, 0); gbinder_writer_append_int32(&w, 0);
        gbinder_writer_append_byte_array(&w, pw, sizeof(pw));
    } else if (op == 4) {
        gbinder_writer_append_int64(&w, challenge);
        gbinder_writer_append_byte_array(&w, handle, sizeof(handle));
        gbinder_writer_append_byte_array(&w, pw, sizeof(pw));
    }
    int status;
    GBinderRemoteReply *reply = gbinder_client_transact_sync_reply(client, op, request, &status);
    GBinderReader r, p, a, t;
    gbinder_remote_reply_init_reader(reply, &r);
    gint32 code, timeout;
    guint64 id, c, auth, ms;
    gsize len;
    gboolean ok = reply && !status && gbinder_reader_read_int32(&r, &code);
    if (ok && challenge == 44) {
        char *msg = gbinder_reader_read_string16(&r);
        ok = code == -8 && msg && !*msg && gbinder_reader_read_int32(&r, &timeout) && !timeout &&
            gbinder_reader_read_int32(&r, &code) && code == -1;
        g_free(msg);
    } else if (ok && op == 2) ok = code == 0 && gbinder_reader_at_end(&r);
    else if (ok) {
        ok = !code && gbinder_reader_start_parcelable(&r, &p, NULL) &&
            gbinder_reader_read_int32(&p, &code) && gbinder_reader_read_int32(&p, &timeout);
        if (ok && op == 3) {
            ok = !code && !timeout && gbinder_reader_read_uint64(&p,&id) && id == 17;
            const void *b = gbinder_reader_read_byte_array(&p,&len);
            ok = ok && b && len == sizeof(handle) && !memcmp(b,handle,len);
        } else if (ok) {
            gboolean retry = challenge == 43;
            ok = code == (retry ? -2 : 0) && timeout == (retry ? 1300 : 0) &&
                gbinder_reader_start_parcelable(&p,&a,NULL) &&
                gbinder_reader_read_uint64(&a,&c) && c == (retry ? 0u : 42u) &&
                gbinder_reader_read_uint64(&a,&id) && id == (retry ? 0u : 17u) &&
                gbinder_reader_read_uint64(&a,&auth) && !auth &&
                gbinder_reader_read_int32(&a,&code) && code == (retry ? 0 : 1) &&
                gbinder_reader_start_parcelable(&a,&t,NULL) &&
                gbinder_reader_read_uint64(&t,&ms) && ms == (retry ? 0u : 7u);
            if (ok) {
                gbinder_reader_finish_parcelable(&t);
                const guint8 *b = gbinder_reader_read_byte_array(&a,&len);
                ok = b && (retry ? !len : len == 32 && !memcmp(b, token+37, len));
            }
        }
    }
    printf("fixture method=%u transport=%d fields=%s\n", op, status, ok ? "pass" : "failed");
    gbinder_remote_reply_unref(reply);
    gbinder_local_request_unref(request);
    return ok;
}

int main(int argc, char **argv)
{
    if (argc != 3) return 2;
    if (!strcmp(argv[1], "serve")) {
        if (setgid(1000) || setuid(1000)) return 1;
        GBinderServiceManager *hw = gbinder_servicemanager_new2(argv[2], "hidl", "hidl");
        GBinderLocalObject *obj = gbinder_servicemanager_new_local_object(hw, HIDL, fixture, NULL);
        const char *manager = "android.hidl.manager@1.2::IServiceManager";
        int status;
        GBinderRemoteObject *registry = gbinder_servicemanager_get_service_sync(hw,
            "android.hidl.manager@1.2::IServiceManager/default", &status);
        if (status || !registry) return 1;
        GBinderClient *client = gbinder_client_new(registry, manager);
        GBinderLocalRequest *add = gbinder_client_new_request(client);
        GBinderWriter w;
        gbinder_local_request_init_writer(add, &w);
        gbinder_writer_append_hidl_string(&w, "default");
        gbinder_writer_append_local_object(&w, obj);
        const char *chain[] = {HIDL, "android.hidl.base@1.0::IBase"};
        gbinder_writer_append_hidl_string_vec(&w, chain, 2);
        GBinderRemoteReply *reply = gbinder_client_transact_sync_reply(client, 12, add, &status);
        if (!reply || status) return 1;
        gbinder_remote_reply_unref(reply);
        gbinder_local_request_unref(add);
        g_main_loop_run(g_main_loop_new(NULL,FALSE));
    } else if (!strcmp(argv[1], "test")) {
        alarm(20);
        GBinderServiceManager *sm = gbinder_servicemanager_new2(argv[2], "aidl5", "aidl3");
        int status;
        GBinderRemoteObject *remote = gbinder_servicemanager_get_service_sync(sm, AIDL "/default", &status);
        if (!remote || status) return 1;
        GBinderClient *client = gbinder_client_new(remote, AIDL);
        return !(test(client,3,0) && test(client,4,42) && test(client,4,43) &&
                 test(client,4,44) && test(client,2,0));
    } else return 2;
    return 0;
}
