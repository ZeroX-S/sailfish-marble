// Run against disposable BinderFS contexts with the Sailfish libgbinder.
#define _POSIX_C_SOURCE 200809L
#include <gbinder.h>
#include <glib.h>
#include <signal.h>
#include <stdio.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>

#include "gbinder_servicemanager_p.h"

#define H10 "android.hidl.manager@1.0::IServiceManager"
#define H11 "android.hidl.manager@1.1::IServiceManager"
#define H12 "android.hidl.manager@1.2::IServiceManager"
#define BASE "android.hidl.base@1.0::IBase"
#define HNOTIFY "android.hidl.manager@1.0::IServiceNotification"
#define AIDL "android.os.IServiceManager"
#define HIDL_PRIMARY "marble.test@1.1::IRadio"
#define HIDL_ALIAS "marble.test@1.0::IRadio"
#define AIDL_FIRST "marble.test.IRadio/slot1"
#define AIDL_SECOND "marble.test.IRadio/slot2"
#define HIDL_FIRST HIDL_PRIMARY "/slot1"
#define HIDL_SECOND HIDL_PRIMARY "/slot2"
#define HIDL_CHAIN 256067662
#define HIDL_DESCRIPTOR 256136003
#define HIDL_PING 256921159
#define AIDL_PING 0x5f504e47u
#define REQUIRE(condition) do { if (!(condition)) g_error("line %d: %s", __LINE__, #condition); } while (0)

static const char *hidl_chain[] = {HIDL_PRIMARY, HIDL_ALIAS, BASE, NULL};

struct events {
    unsigned new_registrations;
    unsigned old_registrations;
    unsigned deaths;
};

static GBinderRemoteReply *call(GBinderClient *client, GBinderLocalRequest *request, guint code)
{
    int status = -1;
    GBinderRemoteReply *reply = gbinder_client_transact_sync_reply(client, code, request, &status);
    gbinder_local_request_unref(request);
    REQUIRE(reply && !status);
    return reply;
}

static GBinderRemoteReply *status_reader(GBinderClient *client, GBinderLocalRequest *request,
                                        guint code, GBinderReader *reader)
{
    GBinderRemoteReply *reply = call(client, request, code);
    gint32 status = -1;
    gbinder_remote_reply_init_reader(reply, reader);
    REQUIRE(gbinder_reader_read_int32(reader, &status) && status == 0);
    return reply;
}

static GBinderServiceManager *manager(const char *dev, gboolean hidl)
{
    GBinderServiceManager *sm = gbinder_servicemanager_new2(dev,
        hidl ? "hidl" : "aidl5", hidl ? "hidl" : "aidl3");
    REQUIRE(sm && gbinder_servicemanager_wait(sm, 3000));
    return sm;
}

static GBinderClient *context_client(GBinderServiceManager *sm, const char *iface)
{
    GBinderRemoteObject *context = gbinder_servicemanager_get_service_sync(sm, H12 "/default", NULL);
    REQUIRE(context);
    return gbinder_client_new(context, iface);
}

static GBinderLocalReply *notification(GBinderLocalObject *object, GBinderRemoteRequest *request,
        guint code, guint flags, int *status, void *data)
{
    (void)object;
    struct events *events = data;
    GBinderReader reader;
    gbinder_remote_request_init_reader(request, &reader);
    const char *iface = gbinder_reader_read_hidl_string_c(&reader);
    const char *instance = gbinder_reader_read_hidl_string_c(&reader);
    gboolean preexisting;
    REQUIRE(code == 1 && (flags & GBINDER_TX_FLAG_ONEWAY));
    REQUIRE(iface && !strcmp(iface, HIDL_PRIMARY) && instance &&
        (!strcmp(instance, "slot1") || !strcmp(instance, "slot2")));
    REQUIRE(gbinder_reader_read_bool(&reader, &preexisting));
    if (preexisting)
        ++events->old_registrations;
    else
        ++events->new_registrations;
    *status = 0;
    return NULL;
}

static void subscribe(GBinderClient *client, GBinderLocalObject *callback, guint code)
{
    GBinderLocalRequest *request = gbinder_client_new_request(client);
    gbinder_local_request_append_hidl_string(request, HIDL_PRIMARY);
    gbinder_local_request_append_hidl_string(request, "");
    gbinder_local_request_append_local_object(request, callback);
    GBinderReader reader;
    GBinderRemoteReply *reply = status_reader(client, request, code, &reader);
    gboolean success;
    REQUIRE(gbinder_reader_read_bool(&reader, &success) && success);
    gbinder_remote_reply_unref(reply);
}

static void publish(const char *hw, const char *aidl)
{
    GBinderServiceManager *hsm = manager(hw, TRUE);
    GBinderServiceManager *asmgr = manager(aidl, FALSE);
    GBinderLocalObject *h1 = gbinder_servicemanager_new_local_object2(hsm, hidl_chain, NULL, NULL);
    GBinderLocalObject *h2 = gbinder_servicemanager_new_local_object2(hsm, hidl_chain, NULL, NULL);
    GBinderLocalObject *a1 = gbinder_servicemanager_new_local_object(asmgr, "marble.test.IRadio", NULL, NULL);
    GBinderLocalObject *a2 = gbinder_servicemanager_new_local_object(asmgr, "marble.test.IRadio", NULL, NULL);
    REQUIRE(h1 && h2 && a1 && a2);
    GBinderClient *legacy = context_client(hsm, H10);
    GBinderLocalRequest *request = gbinder_client_new_request(legacy);
    gbinder_local_request_append_hidl_string(request, "slot1");
    gbinder_local_request_append_local_object(request, h1);
    gboolean valid;
    GBinderReader reader;
    GBinderRemoteReply *reply = status_reader(legacy, request, 2, &reader);
    REQUIRE(gbinder_reader_read_bool(&reader, &valid) && valid);
    gbinder_remote_reply_unref(reply);
    GBinderClient *modern = context_client(hsm, H12);
    request = gbinder_client_new_request(modern);
    gbinder_local_request_append_hidl_string(request, "slot2");
    gbinder_local_request_append_local_object(request, h2);
    gbinder_local_request_append_hidl_string_vec(request, hidl_chain, -1);
    reply = status_reader(modern, request, 12, &reader);
    REQUIRE(gbinder_reader_read_bool(&reader, &valid) && valid);
    gbinder_remote_reply_unref(reply);
    REQUIRE(!gbinder_servicemanager_add_service_sync(asmgr, AIDL_FIRST, a1));
    REQUIRE(!gbinder_servicemanager_add_service_sync(asmgr, AIDL_SECOND, a2));
    puts("P3_TEST_PUBLISHED");
    fflush(stdout);
    g_main_loop_run(g_main_loop_new(NULL, FALSE));
}

static void death(GBinderRemoteObject *object, void *data)
{
    (void)object;
    ++((struct events *)data)->deaths;
}

static void await_count(const unsigned *count, unsigned expected)
{
    gint64 end = g_get_monotonic_time() + 8 * G_USEC_PER_SEC;
    while (*count < expected && g_get_monotonic_time() < end) {
        while (g_main_context_iteration(NULL, FALSE)) {}
        g_usleep(10000);
    }
    REQUIRE(*count == expected);
}

static void check_list(GBinderServiceManager *sm, const char *first, const char *second)
{
    char **names = gbinder_servicemanager_list_sync(sm);
    REQUIRE(names && g_strv_contains((const char *const *)names, first) &&
        g_strv_contains((const char *const *)names, second));
    g_strfreev(names);
}

static void check_aidl_abi(GBinderServiceManager *sm)
{
    // Public libgbinder lookup uses checkService. Exercise legacy getService
    // and the declaration methods through the same handle-zero client.
    GBinderClient *client = sm->client;
    GBinderReader reader;
    GBinderLocalRequest *request = gbinder_client_new_request(client);
    gbinder_local_request_append_string16(request, AIDL_FIRST);
    GBinderRemoteReply *reply = status_reader(client, request, 1, &reader);
    GBinderRemoteObject *object = gbinder_reader_read_object(&reader);
    REQUIRE(object);
    gbinder_remote_object_unref(object);
    gbinder_remote_reply_unref(reply);

    request = gbinder_client_new_request(client);
    gbinder_local_request_append_string16(request, "android.hardware.gnss.IGnss/default");
    reply = status_reader(client, request, 8, &reader);
    gint32 declared;
    REQUIRE(gbinder_reader_read_int32(&reader, &declared) && declared == 1);
    gbinder_remote_reply_unref(reply);

    request = gbinder_client_new_request(client);
    gbinder_local_request_append_string16(request, "android.hardware.gnss.IGnss");
    reply = status_reader(client, request, 9, &reader);
    gint32 instances;
    REQUIRE(gbinder_reader_read_int32(&reader, &instances) && instances == 1);
    char *instance = gbinder_reader_read_string16(&reader);
    REQUIRE(instance && !strcmp(instance, "default"));
    g_free(instance);
    gbinder_remote_reply_unref(reply);
}

static GBinderRemoteObject *check_object(GBinderServiceManager *sm, const char *name,
                                         gboolean hidl, struct events *events)
{
    int status = -1;
    GBinderRemoteObject *object = gbinder_remote_object_ref(gbinder_servicemanager_get_service_sync(sm, name, &status));
    REQUIRE(object && !status);
    GBinderClient *client = gbinder_client_new(object, hidl ? BASE : "marble.test.IRadio");
    gbinder_remote_reply_unref(call(client, NULL, hidl ? HIDL_PING : AIDL_PING));
    if (hidl) {
        GBinderReader reader;
        GBinderRemoteReply *reply = status_reader(client, NULL, HIDL_DESCRIPTOR, &reader);
        const char *descriptor = gbinder_reader_read_hidl_string_c(&reader);
        REQUIRE(descriptor && !strcmp(descriptor, HIDL_PRIMARY));
        gbinder_remote_reply_unref(reply);
        reply = status_reader(client, NULL, HIDL_CHAIN, &reader);
        char **chain = gbinder_reader_read_hidl_string_vec(&reader);
        REQUIRE(chain && g_strv_contains((const char *const *)chain, HIDL_ALIAS));
        g_strfreev(chain);
        gbinder_remote_reply_unref(reply);
    }
    gbinder_client_unref(client);
    REQUIRE(gbinder_remote_object_add_death_handler(object, death, events));
    return object;
}

int main(int argc, char **argv)
{
    if (argc == 4 && !strcmp(argv[1], "publish")) {
        publish(argv[2], argv[3]);
        return 0;
    }
    if (argc != 3)
        return 2;
    struct events events = {0};
    GBinderServiceManager *hsm = manager(argv[1], TRUE);
    GBinderServiceManager *asmgr = manager(argv[2], FALSE);
    GBinderClient *h10 = context_client(hsm, H10);
    GBinderClient *h11 = context_client(hsm, H11);
    GBinderLocalObject *early = gbinder_servicemanager_new_local_object(hsm, HNOTIFY, notification, &events);
    GBinderLocalObject *late = gbinder_servicemanager_new_local_object(hsm, HNOTIFY, notification, &events);
    subscribe(h10, early, 6);
    pid_t child = fork();
    REQUIRE(child >= 0);
    if (!child) {
        execl(argv[0], argv[0], "publish", argv[1], argv[2], (char *)NULL);
        _exit(127);
    }
    await_count(&events.new_registrations, 2);
    subscribe(h10, late, 6);
    await_count(&events.old_registrations, 2);
    subscribe(h11, early, 9);
    subscribe(h11, late, 9);
    check_list(hsm, HIDL_FIRST, HIDL_SECOND);
    guint retries = 50;
    while (retries-- && !gbinder_servicemanager_get_service_sync(asmgr, AIDL_SECOND, NULL))
        g_usleep(100000);
    check_list(asmgr, AIDL_FIRST, AIDL_SECOND);
    check_aidl_abi(asmgr);
    GBinderReader reader;
    GBinderLocalRequest *request = gbinder_client_new_request(h10);
    gbinder_local_request_append_hidl_string(request, HIDL_ALIAS);
    GBinderRemoteReply *reply = status_reader(h10, request, 5, &reader);
    char **instances = gbinder_reader_read_hidl_string_vec(&reader);
    REQUIRE(instances && g_strv_contains((const char *const *)instances, "slot1") &&
        g_strv_contains((const char *const *)instances, "slot2"));
    g_strfreev(instances);
    gbinder_remote_reply_unref(reply);
    request = gbinder_client_new_request(h10);
    gbinder_local_request_append_hidl_string(request, "android.hardware.radio@1.0::IRadio");
    gbinder_local_request_append_hidl_string(request, "slot1");
    reply = status_reader(h10, request, 3, &reader);
    guint8 transport;
    REQUIRE(gbinder_reader_read_uint8(&reader, &transport) && transport == 1);
    gbinder_remote_reply_unref(reply);
    GBinderRemoteObject *objects[] = {
        check_object(hsm, HIDL_ALIAS "/slot1", TRUE, &events),
        check_object(hsm, HIDL_SECOND, TRUE, &events),
        check_object(asmgr, AIDL_FIRST, FALSE, &events),
        check_object(asmgr, AIDL_SECOND, FALSE, &events),
    };
    REQUIRE(kill(child, SIGKILL) == 0 && waitpid(child, NULL, 0) == child);
    await_count(&events.deaths, G_N_ELEMENTS(objects));
    unsigned remaining = 50;
    while (remaining && (gbinder_servicemanager_get_service_sync(hsm, HIDL_FIRST, NULL) ||
            gbinder_servicemanager_get_service_sync(asmgr, AIDL_FIRST, NULL))) {
        --remaining;
        g_usleep(100000);
    }
    REQUIRE(remaining);
    for (unsigned i = 0; i < G_N_ELEMENTS(objects); ++i)
        gbinder_remote_object_unref(objects[i]);
    gbinder_local_object_drop(late);
    gbinder_local_object_drop(early);
    gbinder_client_unref(h11);
    gbinder_client_unref(h10);
    gbinder_servicemanager_unref(asmgr);
    gbinder_servicemanager_unref(hsm);
    puts("P3_QEMU_BINDER_PASS add/legacy-add/list/listByInterface/get/legacy-get/declarations/"
         "getTransport/ping/descriptor/chain/notify/preexisting/unregister/death");
    return 0;
}
