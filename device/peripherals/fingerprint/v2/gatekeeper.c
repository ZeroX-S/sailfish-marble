#define _DEFAULT_SOURCE
#include <gbinder.h>
#include <endian.h>
#include <errno.h>
#include <stddef.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

#include "gatekeeper-ids.h"

#define AIDL "android.hardware.gatekeeper.IGatekeeper"
#define HIDL "android.hardware.gatekeeper@1.0::IGatekeeper"
enum { DELETE_ALL = 1, DELETE_USER, ENROLL, VERIFY };
enum { OK = 0, REENROLL = 1, FAILURE = -1, RETRY = -2, UNSUPPORTED = -3 };
struct response { gint32 code; guint32 timeout; GBinderHidlVec data; };
_Static_assert(sizeof(struct response) == 24, "HIDL GatekeeperResponse");
struct __attribute__((packed)) hat {
    guint8 version;
    guint64 challenge, user, authenticator;
    guint32 type;
    guint64 timestamp;
    guint8 mac[32];
};
_Static_assert(sizeof(struct hat) == 69, "Android hardware auth token");

static void service_error(GBinderWriter *w, int error)
{
    gbinder_writer_append_int32(w, -8); /* EX_SERVICE_SPECIFIC */
    gbinder_writer_append_string16(w, "");
    gbinder_writer_append_int32(w, 0); /* remote stack trace */
    gbinder_writer_append_int32(w, error);
}

static gboolean write_vectors(GBinderReader *r, GBinderWriter *w, unsigned count)
{
    for (unsigned i = 0; i < count; i++) {
        GBinderReader peek;
        gint32 n;
        gbinder_reader_copy(&peek, r);
        if (!gbinder_reader_read_int32(&peek, &n) || n < -1 || n > 65536 ||
            (n > 0 && gbinder_reader_bytes_remaining(&peek) < (((gsize)n + 3) & ~(gsize)3)))
            return FALSE;
        gsize len;
        const void *p = gbinder_reader_read_byte_array(r, &len);
        if (!p) return FALSE;
        gbinder_writer_append_hidl_vec(w, p, len, 1);
    }
    return gbinder_reader_at_end(r);
}

static void write_token(GBinderWriter *w, const struct hat *token)
{
    GBinderWriter a, ts;
    gbinder_writer_start_parcelable(w, &a);
    gbinder_writer_append_int64(&a, token ? token->challenge : 0);
    gbinder_writer_append_int64(&a, token ? token->user : 0);
    gbinder_writer_append_int64(&a, token ? token->authenticator : 0);
    gbinder_writer_append_int32(&a, token ? be32toh(token->type) : 0);
    gbinder_writer_start_parcelable(&a, &ts);
    gbinder_writer_append_int64(&ts, token ? be64toh(token->timestamp) : 0);
    gbinder_writer_finish_parcelable(&ts);
    if (token) gbinder_writer_append_byte_array(&a, token->mac, sizeof(token->mac));
    else gbinder_writer_append_int32(&a, 0);
    gbinder_writer_finish_parcelable(&a);
}

static gboolean translate(GBinderWriter *w, unsigned op, const struct response *res,
                          const guint8 *bytes, gsize size)
{
    if (res->code == FAILURE || res->code == UNSUPPORTED) {
        service_error(w, res->code);
        return TRUE;
    }
    if (op == DELETE_USER) {
        if (res->code == OK) gbinder_writer_append_int32(w, 0);
        else service_error(w, FAILURE);
        return TRUE;
    }
    gboolean retry = res->code == RETRY;
    if (retry) {
        if (!res->timeout || res->timeout > G_MAXINT32 || size) return FALSE;
    } else if (op == ENROLL) {
        if (res->code != OK || size != 58 || bytes[0] > 2) return FALSE; /* packed version followed by SID */
    } else if ((res->code != OK && res->code != REENROLL) ||
               size != sizeof(struct hat) || bytes[0] != 0) return FALSE;

    GBinderWriter out;
    gbinder_writer_append_int32(w, 0);
    gbinder_writer_start_parcelable(w, &out);
    gbinder_writer_append_int32(&out, res->code);
    gbinder_writer_append_int32(&out, retry ? res->timeout : 0);
    if (op == ENROLL) {
        guint64 sid = 0;
        if (!retry) memcpy(&sid, bytes + 1, sizeof(sid));
        gbinder_writer_append_int64(&out, sid);
        if (size) gbinder_writer_append_byte_array(&out, bytes, size);
        else gbinder_writer_append_int32(&out, 0);
    } else write_token(&out, retry ? NULL : (const struct hat *)bytes);
    gbinder_writer_finish_parcelable(&out);
    return TRUE;
}

static GBinderLocalReply *dispatch(GBinderLocalObject *self, GBinderRemoteRequest *request,
    guint op, guint flags, int *status, void *data)
{
    (void)flags;
    *status = -EACCES;
    if (gbinder_remote_request_sender_euid(request) != 0 ||
        g_strcmp0(gbinder_remote_request_interface(request), AIDL)) return NULL;
    GBinderReader in;
    gbinder_remote_request_init_reader(request, &in);
    GBinderLocalReply *reply = gbinder_local_object_new_reply(self);
    GBinderWriter out;
    gbinder_local_reply_init_writer(reply, &out);
    *status = 0;
    if (op == 16777215 || op == 16777214) {
        gbinder_writer_append_int32(&out, 0);
        if (op == 16777215) gbinder_writer_append_int32(&out, 1);
        else gbinder_writer_append_string16(&out, "d877e8a1608a00fd9068bcd7e69ea480a7ea17f0");
        return reply;
    }
    if (op == DELETE_ALL) { /* Optional and global on this shared TEE. */
        service_error(&out, UNSUPPORTED);
        return reply;
    }
    if (op < DELETE_USER || op > VERIFY) {
        gbinder_local_reply_unref(reply);
        *status = -ENOSYS;
        return NULL;
    }
    GBinderClient *client = data;
    GBinderLocalRequest *req = gbinder_client_new_request(client);
    GBinderWriter w;
    gbinder_local_request_init_writer(req, &w);
    guint32 uid;
    guint64 challenge;
    gboolean good = gbinder_reader_read_uint32(&in, &uid);
    guint32 upstream_uid = 0;
    int mapped = good ? private_uid(uid, op == ENROLL, &upstream_uid) : -1;
    if (mapped == 0 && op == DELETE_USER && gbinder_reader_at_end(&in)) {
        gbinder_writer_append_int32(&out, 0);
        gbinder_local_request_unref(req);
        return reply;
    }
    good = good && mapped == 1;
    if (good) gbinder_writer_append_int32(&w, upstream_uid);
    if (good && op == VERIFY) {
        good = gbinder_reader_read_uint64(&in, &challenge);
        if (good) gbinder_writer_append_int64(&w, challenge);
    }
    good = good && write_vectors(&in, &w, op == ENROLL ? 3 : op == VERIFY ? 2 : 0);
    if (good) {
        int transport;
        unsigned code = op == ENROLL ? 1 : op == VERIFY ? 2 : 3;
        GBinderRemoteReply *remote = gbinder_client_transact_sync_reply(client, code, req, &transport);
        GBinderReader r;
        gint32 exception;
        gbinder_remote_reply_init_reader(remote, &r);
        const struct response *res = NULL;
        if (remote && !transport && gbinder_reader_read_int32(&r, &exception) && !exception)
            res = gbinder_reader_read_hidl_struct(&r, struct response);
        GBinderBuffer *child = res && !gbinder_reader_at_end(&r) ? gbinder_reader_read_buffer(&r) : NULL;
        gsize length = child ? child->size : 0;
        good = res && length == res->data.count && length <= 65536 &&
            (!length || child->data == res->data.data.ptr) && gbinder_reader_at_end(&r) &&
            translate(&out, op, res, child ? child->data : NULL, length);
        gbinder_buffer_free(child);
        gbinder_remote_reply_unref(remote);
    }
    if (!good) service_error(&out, FAILURE);
    gbinder_local_request_unref(req);
    return reply;
}

static void disconnected(GBinderRemoteObject *obj, void *unused)
{
    (void)obj; (void)unused;
    fputs("Gatekeeper HIDL peer disconnected\n", stderr);
    _exit(1);
}

int main(int argc, char **argv)
{
    if (argc != 3 || geteuid() || !open_ids()) return 2;
    GBinderServiceManager *hw = gbinder_servicemanager_new2(argv[1], "hidl", "hidl");
    GBinderServiceManager *sm = gbinder_servicemanager_new2(argv[2], "aidl5", "aidl3");
    if (!hw || !sm) return 1;
    GBinderRemoteObject *remote = NULL;
    for (unsigned attempt = 0; !remote; attempt++) {
        if (attempt == 10) fputs("waiting for QTI Gatekeeper registration\n", stderr);
        int status;
        remote = gbinder_servicemanager_get_service_sync(hw, HIDL "/default", &status);
        if (!remote) sleep(1);
    }
    if (!remote) { fputs("Gatekeeper HIDL unavailable\n", stderr); return 1; }
    GBinderClient *client = gbinder_client_new(remote, HIDL);
    gbinder_remote_object_add_death_handler(remote, disconnected, NULL);
    GBinderLocalObject *obj = gbinder_servicemanager_new_local_object(sm, AIDL, dispatch, client);
    gbinder_local_object_set_stability(obj, GBINDER_STABILITY_VINTF);
    if (gbinder_servicemanager_add_service_sync(sm, AIDL "/default", obj)) return 1;
    fputs("Gatekeeper HIDL to AIDL ready\n", stderr);
    g_main_loop_run(g_main_loop_new(NULL, FALSE));
    return 1;
}
