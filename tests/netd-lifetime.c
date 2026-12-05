/* Exercise registration errors and both shutdown signals without a binder device. */
#include <assert.h>
#include <signal.h>
#include <gbinder.h>
#include <glib-unix.h>

static int mode, loops;
static guint sources[2];
static guint64 network_handle;
static guint32 network_reply[3];
static unsigned reply_count;

static void record_int32(guint32 value)
{
    assert(reply_count < G_N_ELEMENTS(network_reply));
    network_reply[reply_count++] = value;
}
static GMainLoop *counted_loop(GMainContext *context, gboolean running)
{
    ++loops;
    return g_main_loop_new(context, running);
}
static void release_loop(GMainLoop *loop)
{
    --loops;
    g_main_loop_unref(loop);
}
static guint watch_signal(int sig, GSourceFunc callback, gpointer data)
{
    return sources[sig == SIGINT] = g_unix_signal_add(sig, callback, data);
}
static gboolean shutdown_idle(gpointer unused)
{
    (void)unused;
    raise(mode);
    return G_SOURCE_REMOVE;
}
#define main netd_main
#define gbinder_servicemanager_new2(...) ((GBinderServiceManager *)&mode)
#define gbinder_servicemanager_wait(...) TRUE
#define gbinder_servicemanager_new_local_object2(sm, ifaces, handler, user) \
    ((void)(ifaces), (void)(handler), (void)(user), mode == -1 ? NULL : (GBinderLocalObject *)&mode)
#define gbinder_servicemanager_add_service_sync(...) (mode == -2 ? -1 : 0)
#define gbinder_local_object_unref(obj) ((void)(obj))
#define gbinder_local_object_drop(obj) ((void)(obj))
#define gbinder_servicemanager_unref(sm) ((void)(sm))
#define gbinder_remote_request_interface(req) ((void)(req), NETD_1_1)
#define gbinder_local_object_new_reply(obj) ((void)(obj), (GBinderLocalReply *)&mode)
#define gbinder_local_reply_init_writer(reply, writer) ((void)(reply), (void)(writer))
#define gbinder_writer_append_int32(writer, value) ((void)(writer), record_int32(value))
#define gbinder_writer_append_int64(writer, value) ((void)(writer), network_handle = (value))
#define g_main_loop_new counted_loop
#define g_main_loop_unref release_loop
#define g_unix_signal_add watch_signal
#include "../device/peripherals/modem/volte/netd-stub.c"
#undef main

int main(void)
{
    int cases[] = {-1, -2, SIGTERM, SIGINT};
    char *argv[] = {"test", NULL};
    for (unsigned i = 0; i < G_N_ELEMENTS(cases); ++i) {
        mode = cases[i];
        if (mode > 0) g_idle_add(shutdown_idle, NULL);
        assert(netd_main(1, argv) == (mode < 0));
        assert(loops == 0);
        if (mode > 0) {
            for (unsigned j = 0; j < 2; ++j)
                assert(!g_main_context_find_source_by_id(NULL, sources[j]));
        }
        printf("netd_case=%d loops_outstanding=%d passed\n", mode, loops);
    }
    NetdState state = {0};
    int status = -1;
    assert(handle_netd(NULL, NULL, TX_CREATE_OEM_NETWORK, 0, &status, &state));
    assert(status == 0 && network_handle == G_GUINT64_CONSTANT(0x00000001cafed00d));
    assert(reply_count == 3 && network_reply[0] == 0 && network_reply[1] == 1 && network_reply[2] == 0);
    printf("netd_network_handle=0x%016" G_GINT64_MODIFIER "x mark=%u passed\n", network_handle, network_reply[1]);
    return 0;
}
