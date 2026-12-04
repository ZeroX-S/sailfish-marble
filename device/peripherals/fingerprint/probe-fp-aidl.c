#include <errno.h>
#include <fcntl.h>
#include <sys/file.h>
#include <gbinder.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define FP "android.hardware.biometrics.fingerprint."
#define CALLBACK FP "ISessionCallback"
#define RECEIPT "/run/marble-fingerprint/backend-goodix"
static gboolean closed;

static GBinderLocalReply *callback(GBinderLocalObject *self, GBinderRemoteRequest *req,
    guint code, guint flags, int *status, void *unused)
{
    (void)flags;
    (void)unused;
    if (code != 16 || g_strcmp0(gbinder_remote_request_interface(req), CALLBACK)) {
        *status = -ENOSYS;
        return NULL;
    }
    closed = TRUE;
    *status = 0;
    return gbinder_local_reply_append_int32(gbinder_local_object_new_reply(self), 0);
}

static GBinderRemoteReply *call(GBinderClient *client, guint code, GBinderLocalRequest *req, GBinderReader *reader)
{
    int status;
    gint32 exception = -1;
    GBinderRemoteReply *reply = gbinder_client_transact_sync_reply(client, code, req, &status);
    gbinder_remote_reply_init_reader(reply, reader);
    if (!reply || status || !gbinder_reader_read_int32(reader, &exception) || exception) {
        fprintf(stderr, "Binder call %u failed (transport %d, exception %d)\n", code, status, exception);
        exit(1);
    }
    return reply;
}

int main(int argc, char **argv)
{
    if (argc != 3 || (strcmp(argv[1], "--props") && strcmp(argv[1], "--session"))) {
        fputs("usage: probe-fp-aidl --props|--session PRIVATE_BINDER\n", stderr);
        return 2;
    }
    alarm(12);
    setvbuf(stdout, NULL, _IOLBF, 0);
    GBinderServiceManager *sm = gbinder_servicemanager_new2(argv[2], "aidl5", "aidl3");
    int status;
    GBinderRemoteObject *obj = gbinder_servicemanager_get_service_sync(sm, FP "IFingerprint/default", &status);
    if (!obj || status) { fputs("IFingerprint/default unavailable\n", stderr); return 1; }
    GBinderClient *fp = gbinder_client_new(obj, FP "IFingerprint");
    GBinderReader r, sensor, common;
    gint32 version, count, id, type;
    GBinderRemoteReply *reply = call(fp, 16777215, NULL, &r);
    if (!gbinder_reader_read_int32(&r, &version) || version != 4) return 1;
    gbinder_remote_reply_unref(reply);
    reply = call(fp, 1, NULL, &r);
    if (!gbinder_reader_read_int32(&r, &count) || count != 1 ||
        !gbinder_reader_start_parcelable(&r, &sensor, NULL) ||
        !gbinder_reader_start_parcelable(&sensor, &common, NULL) ||
        !gbinder_reader_read_int32(&common, &id)) return 1;
    gbinder_reader_finish_parcelable(&common);
    if (!gbinder_reader_read_int32(&sensor, &type) || type != 4) return 1;
    gbinder_reader_finish_parcelable(&sensor);
    gbinder_remote_reply_unref(reply);
    printf("IFingerprint v%d getSensorProps sensorId=%d type=POWER_BUTTON\n", version, id);
    if (!strcmp(argv[1], "--session")) {
        /* The vendor constructor dereferences its legacy device on createSession.
         * Only its successful Goodix open + set_notify path publishes this property. */
        if (access(RECEIPT, F_OK)) { fputs("Goodix backend has not opened\n", stderr); return 3; }
        int lock = open("/run/marble-fingerprint/probe.lock", O_CREAT | O_CLOEXEC | O_RDWR | O_NOFOLLOW, 0600);
        if (lock < 0 || flock(lock, LOCK_EX | LOCK_NB)) { perror("fingerprint session busy"); return 1; }
        GBinderLocalObject *cb = gbinder_servicemanager_new_local_object(sm, CALLBACK, callback, NULL);
        gbinder_local_object_set_stability(cb, GBINDER_STABILITY_VINTF);
        GBinderLocalRequest *req = gbinder_client_new_request(fp);
        gbinder_local_request_append_int32(req, id);
        gbinder_local_request_append_int32(req, 0);
        gbinder_local_request_append_local_object(req, cb);
        reply = call(fp, 2, req, &r);
        GBinderRemoteObject *session = gbinder_reader_read_object(&r);
        if (!session) return 1;
        GBinderClient *client = gbinder_client_new(session, FP "ISession");
        gbinder_remote_reply_unref(reply);
        gbinder_local_request_unref(req);
        reply = call(client, 11, NULL, &r);
        gbinder_remote_reply_unref(reply);
        while (!closed) g_main_context_iteration(NULL, TRUE);
        puts("createSession user=0 close onSessionClosed=1");
        gbinder_client_unref(client);
        gbinder_remote_object_unref(session);
        gbinder_local_object_drop(cb);
        close(lock);
    }
    gbinder_client_unref(fp);
    gbinder_servicemanager_unref(sm);
    return 0;
}
