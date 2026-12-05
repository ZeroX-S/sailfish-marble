#define _DEFAULT_SOURCE
#include <gbinder.h>
#include <endian.h>
#include <errno.h>
#include <fcntl.h>
#include <grp.h>
#include <linux/android/binder.h>
#include <sys/prctl.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>
#include "test-wire.h"
#define HIDL "android.hardware.gatekeeper@1.0::IGatekeeper"
struct response { gint32 code; guint32 timeout; GBinderHidlVec data; };
static const guint8 legacy_handle[58] = { 2, 0x80, 0x70, 0x60, 0x50, 0x40, 0x30, 0x20, 0x10, [57] = 1 };
static const guint8 opaque_handle[64] = { 3, 0x21, 0x55, [63] = 0x79 };
static guint8 password[16];
static guint32 enrolled_uid;

static char mode(void)
{
    char c = 'l';
    int fd = open(TEST_MODE, O_RDONLY);
    if (fd >= 0) {
        if (read(fd, &c, 1) != 1) c = 'l';
        close(fd);
    }
    return c;
}

static gboolean vector(GBinderReader *r, const void *expected, gsize size)
{
    gsize n = 0;
    const void *data = gbinder_reader_read_hidl_byte_vec(r, &n);
    return n == size && (!n || (data && !memcmp(data, expected, n)));
}

static GBinderLocalReply *fixture(GBinderLocalObject *self, GBinderRemoteRequest *req,
    guint op, guint flags, int *status, void *unused)
{
    (void)flags; (void)unused;
    GBinderReader r;
    gbinder_remote_request_init_reader(req, &r);
    guint32 uid;
    guint64 challenge;
    const char trial = mode();
    const guint8 *handle = trial == 'o' ? opaque_handle : legacy_handle;
    const guint handle_len = trial == 'o' ? sizeof(opaque_handle) : sizeof(legacy_handle);
    const guint8 *bytes = NULL;
    guint length = 0;
    guint8 payload[69] = { 0 };
    gint32 code = 0;
    *status = -EINVAL;
    if (g_strcmp0(gbinder_remote_request_interface(req), HIDL) ||
        !gbinder_reader_read_uint32(&r, &uid) || !(uid & UINT32_C(0x80000000))) return NULL;
    if (op == 1) {
        /* Validate the full stock first-enrollment request and exact vector framing. */
        if (!vector(&r, NULL, 0) || !vector(&r, NULL, 0)) return NULL;
        gsize size;
        const void *desired = gbinder_reader_read_hidl_byte_vec(&r, &size);
        if (!desired || size != sizeof(password)) return NULL;
        memcpy(password, desired, size);
        enrolled_uid = uid;
        if (trial == 'f') { code = -1; enrolled_uid = 0; }
        else if (trial != 'z') { bytes = handle; length = handle_len; }
        fputs("GK_ORACLE_ENROLL decoded\n", stderr);
    } else if (op == 2) {
        if (!gbinder_reader_read_uint64(&r, &challenge)) return NULL;
        if (!enrolled_uid || uid != enrolled_uid || trial == 'v') {
            gsize n;
            if (!gbinder_reader_read_hidl_byte_vec(&r, &n) ||
                !gbinder_reader_read_hidl_byte_vec(&r, &n)) return NULL;
            code = -1;
            goto respond;
        }
        if (!vector(&r, handle, handle_len) || !vector(&r, password, sizeof(password))) return NULL;
        const guint64 sid = TEST_SID, auth = TEST_AUTH, timestamp = htobe64(TEST_TIME);
        const guint32 type = htobe32(TEST_TYPE);
        memcpy(payload + 1, &challenge, sizeof(challenge));
        memcpy(payload + 9, &sid, sizeof(sid));
        memcpy(payload + 17, &auth, sizeof(auth));
        memcpy(payload + 25, &type, sizeof(type));
        memcpy(payload + 29, &timestamp, sizeof(timestamp));
        guint8 key[32];
        if (!fixture_key(key)) return NULL;
        GHmac *mac = g_hmac_new(G_CHECKSUM_SHA256, key, sizeof(key));
        g_hmac_update(mac, payload, 37);
        gsize maclen = 32;
        g_hmac_get_digest(mac, payload + 37, &maclen);
        g_hmac_unref(mac);
        explicit_bzero(key, sizeof(key));
        if (trial == 'm') payload[68] ^= 1;
        if (trial == 'b' && challenge == 42) payload[0] = 1;
        bytes = payload;
        length = sizeof(payload);
        fputs(challenge == 42 ? "GK_ORACLE_VERIFY decoded\n" : "GK_ORACLE_VERIFY_FOR_ENROLL decoded\n", stderr);
    } else if (op == 3 && uid == enrolled_uid) {
        if (trial == 'd' || trial == 'a' || trial == 'x') code = -1;
        else {
            explicit_bzero(password, sizeof(password));
            enrolled_uid = 0;
        }
        fputs("GK_ORACLE_DELETE_USER decoded\n", stderr);
    } else return NULL;
respond:
    if (!gbinder_reader_at_end(&r)) return NULL;
    GBinderLocalReply *reply = gbinder_local_object_new_reply(self);
    GBinderWriter w;
    gbinder_local_reply_init_writer(reply, &w);
    struct response *res = gbinder_writer_new0(&w, struct response);
    res->code = code;
    /* A received empty HIDL vector can carry a non-null pointer value even
     * though there are no child bytes to dereference. */
    res->data.data.ptr = trial == 'd' && op == 3 ? res :
        gbinder_writer_memdup(&w, bytes, length);
    res->data.count = length;
    gbinder_writer_append_int32(&w, 0);
    GBinderParent parent = { gbinder_writer_append_buffer_object(&w, res, sizeof(*res)), offsetof(struct response, data) };
    if (length) gbinder_writer_append_buffer_object_with_parent(&w, res->data.data.ptr, length, &parent);
    else if (trial != 'n' && !(trial == 'd' && op == 3)) {
        /* Stock libhidlbase leaves a null child inline without an object-table entry. */
        const struct binder_buffer_object child = {
            .hdr.type = BINDER_TYPE_PTR, .flags = BINDER_BUFFER_FLAG_HAS_PARENT,
            .parent = parent.index, .parent_offset = parent.offset + (trial == 'x' ? 8 : 0)
        };
        gbinder_writer_append_bytes(&w, &child, sizeof(child));
    }
    *status = 0;
    return reply;
}
int main(int argc, char **argv)
{
    if (argc != 3 || strcmp(argv[1], "serve")) return 2;
    if (setgroups(0, NULL) || setgid(1000) || setuid(1000) ||
        prctl(PR_SET_NO_NEW_PRIVS, 1, 0, 0, 0)) return 1;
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
    return 0;
}
