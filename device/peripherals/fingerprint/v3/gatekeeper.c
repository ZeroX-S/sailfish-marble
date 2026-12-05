#define _DEFAULT_SOURCE
#include <gbinder.h>
#include <endian.h>
#include <errno.h>
#include <linux/android/binder.h>
#include <stddef.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

#include "../v2/gatekeeper-ids.h"

#define AIDL "android.hardware.gatekeeper.IGatekeeper"
#define HIDL "android.hardware.gatekeeper@1.0::IGatekeeper"
enum { DELETE_ALL = 1, DELETE_USER, ENROLL, VERIFY };
enum { OK = 0, REENROLL = 1, FAILURE = -1, RETRY = -2, UNSUPPORTED = -3 };
enum { HIDL_ENROLL = 1, HIDL_VERIFY, HIDL_DELETE_USER };
enum { MAX_BLOB = 65536, AOSP_HANDLE_SIZE = 58 };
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

struct byte_array {
    const guint8 *data;
    guint size;
};

struct hidl_reply {
    GBinderRemoteReply *remote;
    GBinderBuffer *child;
    const struct response *response;
    int transport;
    gboolean sent;
    gboolean valid;
};

static void service_error(GBinderWriter *w, int error)
{
    gbinder_writer_append_int32(w, -8); /* EX_SERVICE_SPECIFIC */
    /* fpslave skips the exception and attempts to read a parcelable.
     * An empty message looks like a null parcelable to libgbinder. */
    gbinder_writer_append_string16(w, "Gatekeeper request failed");
    gbinder_writer_append_int32(w, 0); /* remote stack trace */
    gbinder_writer_append_int32(w, error);
}

static gboolean read_vectors(GBinderReader *r, struct byte_array *vectors,
                             gint32 *lengths, unsigned count)
{
    for (unsigned i = 0; i < count; i++) {
        GBinderReader peek;
        gint32 n;
        gbinder_reader_copy(&peek, r);
        if (!gbinder_reader_read_int32(&peek, &n)) return FALSE;
        lengths[i] = n;
        if (n < -1 || n > MAX_BLOB ||
            (n > 0 && gbinder_reader_bytes_remaining(&peek) < (((gsize)n + 3) & ~(gsize)3)))
            return FALSE;
        /* AIDL null and empty arrays both become an empty HIDL vector. */
        if (n <= 0) {
            gbinder_reader_read_int32(r, NULL);
            continue;
        }
        gsize len;
        vectors[i].data = gbinder_reader_read_byte_array(r, &len);
        if (!vectors[i].data || len != (gsize)n) return FALSE;
        vectors[i].size = len;
    }
    return gbinder_reader_at_end(r);
}

static gboolean read_empty_hidl_vector(const GBinderReader *r)
{
    const gsize left = gbinder_reader_bytes_remaining(r);
    if (!left) return TRUE;

    /* HIDL writes a null embedded buffer inline, omitting it from Binder's
     * object table. libgbinder only reads objects indexed by that table. */
    struct binder_buffer_object child;
    if (left != sizeof(child)) return FALSE;
    gsize size;
    const guint8 *parcel = gbinder_reader_get_data(r, &size);
    if (!parcel || size < left) return FALSE;
    memcpy(&child, parcel + size - left, sizeof(child));
    return child.hdr.type == BINDER_TYPE_PTR && child.flags == BINDER_BUFFER_FLAG_HAS_PARENT &&
        !child.buffer && !child.length && !child.parent &&
        child.parent_offset == offsetof(struct response, data);
}

static struct hidl_reply call_hidl(GBinderClient *client, guint op, guint32 uid,
                                  guint64 challenge, const struct byte_array *vectors,
                                  unsigned count)
{
    struct hidl_reply result = { .transport = -EIO, .sent = TRUE };
    GBinderLocalRequest *request = gbinder_client_new_request(client);
    GBinderWriter w;
    gbinder_local_request_init_writer(request, &w);
    gbinder_writer_append_int32(&w, uid);
    if (op == HIDL_VERIFY) gbinder_writer_append_int64(&w, challenge);
    for (unsigned i = 0; i < count; i++)
        gbinder_writer_append_hidl_vec(&w, vectors[i].data, vectors[i].size, 1);
    result.remote = gbinder_client_transact_sync_reply(client, op, request, &result.transport);
    gbinder_local_request_unref(request);
    if (!result.remote || result.transport) return result;

    GBinderReader r;
    gint32 exception;
    gbinder_remote_reply_init_reader(result.remote, &r);
    if (!gbinder_reader_read_int32(&r, &exception) || exception) return result;
    result.response = gbinder_reader_read_hidl_struct(&r, struct response);
    if (!result.response) return result;
    const GBinderHidlVec *vec = &result.response->data;
    /* A zero-count vector need not have a null data pointer. No bytes are
     * readable through it. Accept only valid empty embedded-buffer framing. */
    if (!vec->count && read_empty_hidl_vector(&r)) {
        result.valid = TRUE;
    } else if (vec->data.ptr && vec->count <= MAX_BLOB) {
        result.child = gbinder_reader_read_buffer(&r);
        result.valid = result.child && result.child->size == vec->count &&
            result.child->data == vec->data.ptr && gbinder_reader_at_end(&r);
    }
    return result;
}

static void free_hidl(struct hidl_reply *result)
{
    gbinder_buffer_free(result->child);
    gbinder_remote_reply_unref(result->remote);
}

static const struct hat *checked_token(const struct hidl_reply *result, guint64 challenge)
{
    if (!result->valid || (result->response->code != OK && result->response->code != REENROLL) ||
        !result->child || result->child->size != sizeof(struct hat)) return NULL;
    const struct hat *token = result->child->data;
    return token->version == 0 && token->challenge == challenge ? token : NULL;
}

static void log_call(const char *op, const char *result, guint32 uid, const gint32 *lengths,
                     const struct hidl_reply *reply)
{
    const struct response *res = reply->response;
    const unsigned size = res ? res->data.count : 0;
    const int hat_ver = reply->valid && op[0] == 'V' && size == sizeof(struct hat) ?
        ((const struct hat *)reply->child->data)->version : -1;
    char transport[16] = "n/a";
    char code[16] = "n/a";
    if (reply->sent)
        snprintf(transport, sizeof(transport), "%d", reply->transport);
    if (res) snprintf(code, sizeof(code), "%d", res->code);
    fprintf(stderr, "gatekeeper op=%s mapped_uid=0x%08x req_lens=[%d,%d,%d] "
        "hidl_transport=%s hidl_code=%s hidl_len=%u hat_ver=%d result=%s\n",
        op, uid, lengths[0], lengths[1], lengths[2], transport, code, size, hat_ver, result);
}

static gboolean enroll_sid(GBinderClient *client, guint32 uid, struct byte_array handle,
                           struct byte_array password, guint64 *sid)
{
    if (handle.size == AOSP_HANDLE_SIZE && handle.data[0] <= 2) {
        memcpy(sid, handle.data + 1, sizeof(*sid));
        if (*sid) return TRUE;
    }
    /* QTI returns opaque TA bytes. For other layouts obtain the SID from a
     * verified token for the freshly enrolled credential. Never guess an offset. */
    guint64 challenge;
    if (getrandom(&challenge, sizeof(challenge), 0) != sizeof(challenge)) return FALSE;
    challenge |= G_GUINT64_CONSTANT(1);
    const struct byte_array args[] = { handle, password };
    struct hidl_reply reply = call_hidl(client, HIDL_VERIFY, uid, challenge, args, G_N_ELEMENTS(args));
    const struct hat *token = checked_token(&reply, challenge);
    const gboolean ok = token && token->user;
    if (ok) *sid = token->user;
    const gint32 lengths[] = { handle.size, password.size, -2 };
    log_call("VERIFY_FOR_ENROLL", ok ? "ok" : "failed", uid, lengths, &reply);
    free_hidl(&reply);
    return ok;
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

static const char *translate(GBinderWriter *w, unsigned op, GBinderClient *client, guint32 uid,
                             guint64 challenge, const struct byte_array *args,
                             const struct hidl_reply *reply)
{
    if (!reply->valid) return "hidl_reply_invalid";
    const struct response *res = reply->response;
    const struct byte_array blob = { reply->child ? reply->child->data : NULL, res->data.count };
    if (res->code == FAILURE || res->code == UNSUPPORTED) return "hidl_rejected";
    if (op == DELETE_USER) {
        if (res->code != OK || blob.size) return "hidl_status_invalid";
        gbinder_writer_append_int32(w, 0);
        return NULL;
    }
    gboolean retry = res->code == RETRY;
    guint64 sid = 0;
    const struct hat *token = NULL;
    if (retry) {
        if (!res->timeout || res->timeout > G_MAXINT32 || blob.size) return "hidl_retry_invalid";
    } else if (op == ENROLL) {
        if (res->code != OK || !blob.size) return "hidl_enroll_invalid";
        if (!enroll_sid(client, uid, blob, args[2], &sid)) return "hidl_enroll_sid_unavailable";
    } else {
        token = checked_token(reply, challenge);
        if (!token) return "hidl_hat_invalid";
    }

    GBinderWriter out;
    gbinder_writer_append_int32(w, 0);
    gbinder_writer_start_parcelable(w, &out);
    gbinder_writer_append_int32(&out, res->code);
    gbinder_writer_append_int32(&out, retry ? res->timeout : 0);
    if (op == ENROLL) {
        gbinder_writer_append_int64(&out, sid);
        if (blob.size) gbinder_writer_append_byte_array(&out, blob.data, blob.size);
        else gbinder_writer_append_int32(&out, 0);
    } else write_token(&out, token);
    gbinder_writer_finish_parcelable(&out);
    return NULL;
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
    guint32 uid;
    guint64 challenge = 0;
    gint32 lengths[] = { -2, -2, -2 }; /* -2 means absent, -1 means AIDL null. */
    struct byte_array args[3] = { { 0 } };
    struct hidl_reply upstream = { 0 };
    const unsigned count = op == ENROLL ? 3 : op == VERIFY ? 2 : 0;
    const char *name = op == ENROLL ? "ENROLL" : op == VERIFY ? "VERIFY" : "DELETE_USER";
    gboolean good = gbinder_reader_read_uint32(&in, &uid);
    if (good && op == VERIFY) good = gbinder_reader_read_uint64(&in, &challenge);
    good = good && read_vectors(&in, args, lengths, count);
    if (good && op == ENROLL) good = args[2].size && (!args[0].size == !args[1].size);
    if (good && op == VERIFY) good = args[0].size && args[1].size;
    guint32 upstream_uid = 0;
    const char *result = "request_invalid";
    int mapped = good ? private_uid(uid, op == ENROLL, &upstream_uid) : -1;
    if (mapped == 0 && op == DELETE_USER) {
        gbinder_writer_append_int32(&out, 0);
        result = NULL;
    } else if (mapped == 1) {
        const guint code = op == ENROLL ? HIDL_ENROLL : op == VERIFY ? HIDL_VERIFY : HIDL_DELETE_USER;
        upstream = call_hidl(client, code, upstream_uid, challenge, args, count);
        result = translate(&out, op, client, upstream_uid, challenge, args, &upstream);
    } else if (good) {
        upstream_uid = 0;
        result = mapped == 0 ? "mapping_missing" : "mapping_error";
    }
    if (result) {
        const int error = upstream.valid && upstream.response->code == UNSUPPORTED ?
            UNSUPPORTED : FAILURE;
        if (op == ENROLL || op == VERIFY) {
            /* This private service serves stock fpslave. It skips Binder's
             * exception and branches on the first int in the response object. */
            GBinderWriter body;
            gbinder_writer_append_int32(&out, 0);
            gbinder_writer_start_parcelable(&out, &body);
            gbinder_writer_append_int32(&body, error);
            gbinder_writer_append_int32(&body, 0);
            if (op == ENROLL) {
                gbinder_writer_append_int64(&body, 0);
                gbinder_writer_append_int32(&body, 0);
            } else gbinder_writer_append_int32(&body, 0); /* No HAT on failure. */
            gbinder_writer_finish_parcelable(&body);
        } else service_error(&out, error);
    }
    log_call(name, result ? result : "ok", upstream_uid, lengths, &upstream);
    free_hidl(&upstream);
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
