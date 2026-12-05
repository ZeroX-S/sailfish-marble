#define _DEFAULT_SOURCE
#include <errno.h>
#include <gbinder.h>
#include <stdio.h>
#include <unistd.h>

#define SHARED_SECRET "android.hardware.security.sharedsecret.ISharedSecret"
enum { GET_PARAMETERS = 1, COMPUTE_SECRET = 2, SECRET_SIZE = 32 };

/* AIDL non-null byte[] accepts an empty seed, with a 32-byte nonce/check. */
static const guint8 *read_bytes(GBinderReader *r, gboolean optional, gsize *size)
{
    GBinderReader peek;
    gint32 count;
    gbinder_reader_copy(&peek, r);
    if (!gbinder_reader_read_int32(&peek, &count) ||
        (count != SECRET_SIZE && !(optional && count == 0)))
        return NULL;
    return gbinder_reader_read_byte_array(r, size);
}

static int reply_status(GBinderRemoteReply *reply, int transport, GBinderReader *r)
{
    gint32 exception;
    if (transport) return transport;
    if (!reply) return -EIO;
    gbinder_remote_reply_init_reader(reply, r);
    if (!gbinder_reader_read_int32(r, &exception)) return -EBADMSG;
    if (exception == -8) { /* EX_SERVICE_SPECIFIC */
        gint32 stack, error;
        if (gbinder_reader_skip_string16(r) && gbinder_reader_read_int32(r, &stack) &&
            stack == 0 && gbinder_reader_read_int32(r, &error) && error) return error;
    }
    return exception;
}

static int negotiate(GBinderClient *client)
{
    GBinderReader reader, parameters;
    int transport = 0;
    GBinderRemoteReply *reply = gbinder_client_transact_sync_reply(
        client, GET_PARAMETERS, NULL, &transport);
    int rc = reply_status(reply, transport, &reader);
    gboolean present;
    if (!rc && (!gbinder_reader_start_parcelable(&reader, &parameters, &present) || !present))
        rc = -EBADMSG;

    gsize seed_size, nonce_size;
    const guint8 *seed = NULL, *nonce = NULL;
    if (!rc) {
        seed = read_bytes(&parameters, TRUE, &seed_size);
        nonce = read_bytes(&parameters, FALSE, &nonce_size);
        if (!seed || !nonce || !gbinder_reader_at_end(&parameters) ||
            !gbinder_reader_at_end(&reader)) rc = -EBADMSG;
        gbinder_reader_finish_parcelable(&parameters);
    }
    fprintf(stderr, "keymint-init transaction=%d status=%d\n", GET_PARAMETERS, rc);
    if (rc) {
        gbinder_remote_reply_unref(reply);
        return rc;
    }

    GBinderLocalRequest *request = gbinder_client_new_request(client);
    GBinderWriter writer, parcelable;
    gbinder_local_request_init_writer(request, &writer);
    gbinder_writer_append_int32(&writer, 1); /* One VINTF participant in this chroot. */
    gbinder_writer_start_parcelable(&writer, &parcelable);
    gbinder_writer_append_byte_array(&parcelable, seed, seed_size);
    gbinder_writer_append_byte_array(&parcelable, nonce, nonce_size);
    gbinder_writer_finish_parcelable(&parcelable);
    gbinder_remote_reply_unref(reply);

    transport = 0;
    reply = gbinder_client_transact_sync_reply(client, COMPUTE_SECRET, request, &transport);
    gbinder_local_request_unref(request);
    rc = reply_status(reply, transport, &reader);
    gsize check_size;
    if (!rc && (!read_bytes(&reader, FALSE, &check_size) || !gbinder_reader_at_end(&reader)))
        rc = -EBADMSG;
    fprintf(stderr, "keymint-init transaction=%d status=%d\n", COMPUTE_SECRET, rc);
    gbinder_remote_reply_unref(reply);
    return rc;
}

int main(void)
{
    if (geteuid() != 1000 || getegid() != 1000) return 2;
    alarm(20); /* Bound synchronous Binder calls as well as service discovery. */
    GBinderServiceManager *manager = gbinder_servicemanager_new2("/dev/binder", "aidl5", "aidl3");
    GBinderRemoteObject *object = NULL;
    int status = -ENODEV;
    if (manager) {
        for (unsigned attempt = 0; attempt < 100; attempt++) {
            object = gbinder_servicemanager_get_service_sync(manager, SHARED_SECRET "/default", &status);
            if (object) break;
            usleep(100000);
        }
    }
    if (!object && !status) status = -ETIMEDOUT;
    fprintf(stderr, "keymint-init transaction=0 status=%d\n", status);
    if (object && !status) {
        GBinderClient *client = gbinder_client_new(object, SHARED_SECRET);
        status = negotiate(client);
        gbinder_client_unref(client);
    }
    gbinder_servicemanager_unref(manager);
    return status != 0;
}
