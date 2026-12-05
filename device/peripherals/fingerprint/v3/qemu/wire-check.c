#include <gbinder.h>
#include <stdio.h>
#include <string.h>

#define AIDL "android.hardware.gatekeeper.IGatekeeper"
static const guint8 credential[16] = "fixture";

static gboolean check(GBinderClient *c, int op, int expected, guint8 handle[58])
{
    const guint64 challenge = 421;
    GBinderLocalRequest *req = gbinder_client_new_request(c);
    GBinderWriter w;
    gbinder_local_request_init_writer(req, &w);
    gbinder_writer_append_int32(&w, 71005);
    if (op == 3) {
        gbinder_writer_append_int32(&w, -1);
        gbinder_writer_append_int32(&w, -1);
        gbinder_writer_append_byte_array(&w, credential, sizeof(credential));
    } else if (op == 4) {
        gbinder_writer_append_int64(&w, challenge);
        gbinder_writer_append_byte_array(&w, handle, 58);
        gbinder_writer_append_byte_array(&w, credential, sizeof(credential));
    }
    int transport, exception, code, timeout;
    GBinderRemoteReply *reply = gbinder_client_transact_sync_reply(c, op, req, &transport);
    GBinderReader r, p;
    gbinder_remote_reply_init_reader(reply, &r);
    gboolean ok = reply && !transport && gbinder_reader_read_int32(&r,&exception);
    if (op == 2 && expected) {
        gint32 stack;
        ok = ok && exception == -8;
        char *message = ok ? gbinder_reader_read_string16(&r) : NULL;
        ok = message && gbinder_reader_read_int32(&r, &stack) && !stack &&
            gbinder_reader_read_int32(&r, &code) && code == expected && gbinder_reader_at_end(&r);
        g_free(message);
    } else if (op == 2) ok = ok && !exception && gbinder_reader_at_end(&r);
    else ok = ok && gbinder_reader_start_parcelable(&r,&p,NULL) &&
        !exception &&
        gbinder_reader_read_int32(&p,&code) && code == expected &&
        gbinder_reader_read_int32(&p,&timeout) && !timeout;
    if (ok && op == 3) {
        guint64 sid;
        gsize n = 0;
        ok = gbinder_reader_read_uint64(&p,&sid) && sid;
        const guint8 *data = gbinder_reader_read_byte_array(&p,&n);
        ok = ok && data && n == 58;
        if (ok) memcpy(handle,data,n);
    }
    if (ok && op == 4 && !expected) {
        GBinderReader hat;
        guint64 got;
        ok = gbinder_reader_start_parcelable(&p,&hat,NULL) &&
            gbinder_reader_read_uint64(&hat,&got) && got == challenge;
    }
    gbinder_remote_reply_unref(reply);
    gbinder_local_request_unref(req);
    printf("wire op=%d expected=%d accepted=%d\n", op, expected, ok);
    return ok;
}

static gboolean set_mode(const char *path, char mode)
{
    FILE *file = fopen(path, "w");
    if (!file) return FALSE;
    const gboolean written = fputc(mode, file) == mode;
    return fclose(file) == 0 && written;
}

int main(int argc, char **argv)
{
    if (argc != 3) return 2;
    GBinderServiceManager *sm = gbinder_servicemanager_new2(argv[1], "aidl5","aidl3");
    int status;
    GBinderRemoteObject *obj = gbinder_servicemanager_get_service_sync(sm,AIDL "/default",&status);
    if (status || !obj) return 1;
    GBinderClient *c = gbinder_client_new(obj,AIDL);
    guint8 handle[58];
    return !(check(c,3,0,handle) && check(c,4,0,handle) &&
             set_mode(argv[2], 'd') && check(c,2,-1,handle) && check(c,4,0,handle) &&
             set_mode(argv[2], 'a') && check(c,2,-1,handle) &&
             set_mode(argv[2], 'x') && check(c,2,-1,handle) &&
             set_mode(argv[2], 'l') && check(c,2,0,handle) && check(c,4,-1,handle) &&
             check(c,3,0,handle) && set_mode(argv[2], 'n') && check(c,2,0,handle));
}
