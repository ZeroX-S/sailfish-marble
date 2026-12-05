#define _DEFAULT_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <gbinder.h>
#include <grp.h>
#include <string.h>
#include <unistd.h>

#define SHARED_SECRET "android.hardware.security.sharedsecret.ISharedSecret"
#define DATA "/data/vendor/gf_data/"
static const guint8 seed[32] = "QEMU-KEYMINT-SEED!!!!!!!!!!!!!!!";
static const guint8 nonce[32] = "QEMU-KEYMINT-NONCE!!!!!!!!!!!!!!";
static gboolean got_parameters;
static char mode;

static gboolean expect_bytes(GBinderReader *r, const guint8 *value, gsize expected)
{
    gsize size;
    const guint8 *received = gbinder_reader_read_byte_array(r, &size);
    return received && size == expected && (!size || !memcmp(received, value, size));
}

static int record_compute(void)
{
    int fd = open(DATA "qemu-keymint-compute", O_WRONLY | O_CREAT | O_TRUNC | O_NOFOLLOW, 0600);
    if (fd < 0) return -errno;
    int result = write(fd, mode == 'e' ? "empty\n" : "full\n", mode == 'e' ? 6 : 5) < 0 ? -errno : 0;
    close(fd);
    return result;
}

static GBinderLocalReply *dispatch(GBinderLocalObject *self, GBinderRemoteRequest *request,
    guint code, guint flags, int *status, void *unused)
{
    (void)flags;
    (void)unused;
    *status = -EINVAL;
    if (gbinder_remote_request_sender_euid(request) != 1000 ||
        g_strcmp0(gbinder_remote_request_interface(request), SHARED_SECRET)) return NULL;

    const gint32 seed_size = mode == 'e' ? 0 : sizeof(seed);
    /* AIDL parcelable size includes its own four-byte length field. */
    const gint32 parcel_size = 12 + seed_size + sizeof(nonce);
    GBinderReader reader;
    gbinder_remote_request_init_reader(request, &reader);
    if (code == 1) {
        if (!gbinder_reader_at_end(&reader)) return NULL;
    } else if (code == 2) {
        gint32 count, present, size;
        if (!got_parameters || !gbinder_reader_read_int32(&reader, &count) || count != 1 ||
            !gbinder_reader_read_int32(&reader, &present) || present != 1 ||
            !gbinder_reader_read_int32(&reader, &size) || size != parcel_size ||
            !expect_bytes(&reader, seed, seed_size) || !expect_bytes(&reader, nonce, sizeof(nonce)) ||
            !gbinder_reader_at_end(&reader)) return NULL;
    } else return NULL;

    GBinderLocalReply *reply = gbinder_local_object_new_reply(self);
    GBinderWriter writer;
    gbinder_local_reply_init_writer(reply, &writer);
    *status = 0;
    if (code == 2 && mode == 'f') {
        gbinder_writer_append_int32(&writer, -8);
        /* A service failure may carry sensitive text. It must never be logged by the client. */
        gbinder_writer_append_string16(&writer, "QEMU-KEYMINT-NONCE!!!!!!!!!!!!!!");
        gbinder_writer_append_int32(&writer, 0);
        gbinder_writer_append_int32(&writer, -42);
        return reply;
    }

    gbinder_writer_append_int32(&writer, 0);
    if (code == 1) {
        got_parameters = TRUE;
        gbinder_writer_append_int32(&writer, 1);
        gbinder_writer_append_int32(&writer, parcel_size);
        gbinder_writer_append_int32(&writer, seed_size);
        gbinder_writer_append_bytes(&writer, seed, seed_size);
        gbinder_writer_append_int32(&writer, sizeof(nonce));
        gbinder_writer_append_bytes(&writer, nonce, sizeof(nonce));
    } else {
        *status = record_compute();
        GHmac *mac = g_hmac_new(G_CHECKSUM_SHA256, seed, seed_size);
        guint8 check[32];
        gsize size = sizeof(check);
        g_hmac_update(mac, nonce, sizeof(nonce));
        g_hmac_get_digest(mac, check, &size);
        g_hmac_unref(mac);
        gbinder_writer_append_byte_array(&writer, check, size);
        explicit_bzero(check, sizeof(check));
    }
    return reply;
}

int main(void)
{
    if (setgroups(0, NULL) || setgid(1000) || setuid(1000)) return 1;
    int fd = open(DATA "keymint-fixture-mode", O_RDONLY);
    if (fd >= 0) {
        if (read(fd, &mode, 1) != 1) return 1;
        close(fd);
    }
    sleep(1); /* Exercise service discovery while the initializer is already waiting. */
    const char *const interfaces[] = {
        "android.hardware.security.keymint.IKeyMintDevice",
        "android.hardware.security.secureclock.ISecureClock",
        SHARED_SECRET,
    };
    GBinderServiceManager *manager = gbinder_servicemanager_new2("/dev/binder", "aidl5", "aidl3");
    if (!manager) return 1;
    for (unsigned i = 0; i < G_N_ELEMENTS(interfaces); i++) {
        GBinderLocalObject *object = gbinder_servicemanager_new_local_object(manager, interfaces[i], dispatch, NULL);
        char *name = g_strconcat(interfaces[i], "/default", NULL);
        int status = gbinder_servicemanager_add_service_sync(manager, name, object);
        g_free(name);
        if (status) return 1;
    }
    g_main_loop_run(g_main_loop_new(NULL, FALSE));
    return 0;
}
