// Private BinderFS service registries for the Marble radio and location island.
#define _GNU_SOURCE
#include <errno.h>
#include <gbinder.h>
#include <glib-unix.h>
#include <signal.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/stat.h>
#include <unistd.h>

#include "gbinder_ipc.h"
#include "gbinder_driver.h"
#undef BINDER_VERSION
#undef BINDER_SET_MAX_THREADS
#include <linux/android/binder.h>

#define H10 "android.hidl.manager@1.0::IServiceManager"
#define H11 "android.hidl.manager@1.1::IServiceManager"
#define H12 "android.hidl.manager@1.2::IServiceManager"
#define BASE "android.hidl.base@1.0::IBase"
#define HNOTIFY "android.hidl.manager@1.0::IServiceNotification"
#define AIDL "android.os.IServiceManager"
#define ANOTIFY "android.os.IServiceCallback"
#define INTERFACE_CHAIN 256067662
#define MAX_SERVICES 512
#define MAX_LISTENERS 128
#define MAX_NAME 255

static const char *const hidl_interfaces[] = {H12, H11, H10, BASE, NULL};
static const char *const aidl_interfaces[] = {AIDL, NULL};

enum hidl_transaction {
    H_GET = 1, H_ADD, H_TRANSPORT, H_LIST, H_LIST_BY_INTERFACE, H_SUBSCRIBE,
    H_DEBUG_DUMP, H_PASSTHROUGH_CLIENT, H_UNSUBSCRIBE, H_CLIENT_CALLBACK,
    H_REMOVE_CLIENT_CALLBACK, H_ADD_WITH_CHAIN, H_MANIFEST, H_TRY_UNREGISTER
};

enum aidl_transaction {
    A_GET = 1, A_GET_WITH_METADATA, A_CHECK, A_ADD, A_LIST, A_SUBSCRIBE, A_UNSUBSCRIBE, A_DECLARED,
    A_INSTANCES
};

struct registry {
    gboolean hidl;
    GHashTable *services;
    GHashTable *declared;
    GPtrArray *listeners;
};

struct service {
    GBinderRemoteObject *object;
    gulong watch;
    uid_t owner;
    guint32 priority;
};

struct listener {
    struct registry *registry;
    GBinderRemoteObject *object;
    gulong watch;
    char *iface;
    char *instance;
};

static gboolean valid_name(const char *name)
{
    return name && *name && strlen(name) <= MAX_NAME &&
        strspn(name, "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_./:@-") == strlen(name);
}

static gboolean valid_iface(const char *name)
{
    return valid_name(name) && ((strchr(name, '@') != NULL) && strstr(name, "::")) &&
        !strchr(name, '/');
}

static gboolean may_register(GBinderRemoteRequest *request)
{
    uid_t uid = gbinder_remote_request_sender_euid(request);
    return uid == 0 || uid == 1000 || uid == 1001 || uid == 1021;
}

static void service_free(gpointer data)
{
    struct service *service = data;
    gbinder_remote_object_remove_handler(service->object, service->watch);
    gbinder_remote_object_unref(service->object);
    g_free(service);
}

static void listener_free(gpointer data)
{
    struct listener *listener = data;
    gbinder_remote_object_remove_handler(listener->object, listener->watch);
    gbinder_remote_object_unref(listener->object);
    g_free(listener->iface);
    g_free(listener->instance);
    g_free(listener);
}

static void service_died(GBinderRemoteObject *object, void *data)
{
    struct registry *registry = data;
    GHashTableIter iter;
    gpointer value;
    g_hash_table_iter_init(&iter, registry->services);
    while (g_hash_table_iter_next(&iter, NULL, &value)) {
        struct service *service = value;
        if (service->object == object)
            g_hash_table_iter_remove(&iter);
    }
}

static void listener_died(GBinderRemoteObject *object, void *data)
{
    struct registry *registry = data;
    for (guint i = registry->listeners->len; i > 0; --i) {
        struct listener *listener = registry->listeners->pdata[i - 1];
        if (listener->object == object)
            g_ptr_array_remove_index(registry->listeners, i - 1);
    }
}

static void notify(struct listener *listener, const char *key, struct service *service,
                   gboolean preexisting)
{
    struct registry *registry = listener->registry;
    const char *separator = strchr(key, '/');
    if (registry->hidl) {
        if (!separator || strlen(listener->iface) != (size_t)(separator - key) ||
            strncmp(key, listener->iface, separator - key) ||
            (*listener->instance && strcmp(listener->instance, separator + 1)))
            return;
    } else if (strcmp(listener->iface, key)) {
        return;
    }

    GBinderClient *client = gbinder_client_new(listener->object, registry->hidl ? HNOTIFY : ANOTIFY);
    GBinderLocalRequest *request = gbinder_client_new_request(client);
    GBinderWriter writer;
    gbinder_local_request_init_writer(request, &writer);
    if (registry->hidl) {
        gbinder_writer_append_hidl_string_copy(&writer, listener->iface);
        gbinder_writer_append_hidl_string_copy(&writer, separator + 1);
        gbinder_writer_append_bool(&writer, preexisting);
    } else {
        gbinder_writer_append_string16(&writer, key);
        gbinder_writer_append_remote_object(&writer, service->object);
    }
    gbinder_client_transact(client, 1, GBINDER_TX_FLAG_ONEWAY, request, NULL, NULL, NULL);
    gbinder_local_request_unref(request);
    gbinder_client_unref(client);
}

static gboolean update_listener(struct registry *registry, const char *iface, const char *instance,
                                 GBinderRemoteObject *object, gboolean add)
{
    if (!valid_name(iface) || (registry->hidl && !valid_iface(iface)) ||
        !instance || (*instance && !valid_name(instance)) || !object)
        return FALSE;

    gboolean found = FALSE;
    for (guint i = registry->listeners->len; i > 0; --i) {
        struct listener *listener = registry->listeners->pdata[i - 1];
        if (listener->object == object && !strcmp(listener->iface, iface) &&
            !strcmp(listener->instance, instance)) {
            if (add)
                return TRUE;
            g_ptr_array_remove_index(registry->listeners, i - 1);
            found = TRUE;
        }
    }

    if (!add || registry->listeners->len == MAX_LISTENERS)
        return found;

    struct listener *listener = g_new0(struct listener, 1);
    listener->registry = registry;
    listener->iface = g_strdup(iface);
    listener->instance = g_strdup(instance);
    listener->object = gbinder_remote_object_ref(object);
    listener->watch = gbinder_remote_object_add_death_handler(object, listener_died, registry);
    g_ptr_array_add(registry->listeners, listener);

    GHashTableIter iter;
    gpointer key, value;
    g_hash_table_iter_init(&iter, registry->services);
    while (g_hash_table_iter_next(&iter, &key, &value))
        notify(listener, key, value, TRUE);
    return TRUE;
}

static gboolean publish(struct registry *registry, GBinderRemoteObject *object,
                        uid_t owner, guint32 priority, GPtrArray *keys)
{
    if (!object || !keys->len || g_hash_table_size(registry->services) + keys->len > MAX_SERVICES)
        return FALSE;
    for (guint i = 0; i < keys->len; ++i) {
        struct service *old = g_hash_table_lookup(registry->services, keys->pdata[i]);
        if (old && old->owner != owner)
            return FALSE;
    }
    for (guint i = 0; i < keys->len; ++i) {
        const char *key = keys->pdata[i];
        struct service *service = g_new0(struct service, 1);
        service->owner = owner;
        service->priority = priority;
        service->object = gbinder_remote_object_ref(object);
        service->watch = gbinder_remote_object_add_death_handler(object, service_died, registry);
        g_hash_table_replace(registry->services, g_strdup(key), service);
        for (guint j = 0; j < registry->listeners->len; ++j)
            notify(registry->listeners->pdata[j], key, service, FALSE);
    }
    g_print("marble_radio_binder=registered|domain=%s|name=%s|aliases=%u\n",
        registry->hidl ? "hidl" : "aidl", (char *)keys->pdata[0], keys->len);
    return TRUE;
}

static gint compare_names(gconstpointer a, gconstpointer b)
{
    return g_strcmp0(*(char *const *)a, *(char *const *)b);
}

static GPtrArray *list_names(GHashTable *table, const char *iface, guint32 priority)
{
    GPtrArray *names = g_ptr_array_new();
    GHashTableIter iter;
    gpointer key, value;
    size_t length = iface ? strlen(iface) : 0;
    g_hash_table_iter_init(&iter, table);
    while (g_hash_table_iter_next(&iter, &key, &value)) {
        const char *name = key;
        if (iface) {
            if (strncmp(iface, name, length) || name[length] != '/')
                continue;
            name += length + 1;
        }
        if (priority && !(((struct service *)value)->priority & priority))
            continue;
        g_ptr_array_add(names, (gpointer)name);
    }
    g_ptr_array_sort(names, compare_names);
    return names;
}

static gboolean hidl_list(GBinderWriter *writer, GBinderReader *reader, GHashTable *table, gboolean filter)
{
    const char *iface = filter ? gbinder_reader_read_hidl_string_c(reader) : NULL;
    if ((filter && !valid_iface(iface)) || !gbinder_reader_at_end(reader))
        return FALSE;
    GPtrArray *names = list_names(table, iface, 0);
    for (guint i = 0; i < names->len; ++i)
        names->pdata[i] = gbinder_writer_strdup(writer, names->pdata[i]);
    gbinder_writer_append_hidl_string_vec(writer, (const char **)names->pdata, names->len);
    g_ptr_array_unref(names);
    return TRUE;
}

static char **fetch_chain(GBinderRemoteObject *object)
{
    // Legacy v1.0 add accepts only an object. Modern HIDL passes its chain in addWithChain.
    GBinderClient *client = gbinder_client_new(object, BASE);
    GBinderRemoteReply *reply = gbinder_client_transact_sync_reply(client, INTERFACE_CHAIN, NULL, NULL);
    char **chain = NULL;
    if (reply) {
        GBinderReader reader;
        gint32 status;
        gbinder_remote_reply_init_reader(reply, &reader);
        if (gbinder_reader_read_int32(&reader, &status) && status == 0)
            chain = gbinder_reader_read_hidl_string_vec(&reader);
        gbinder_remote_reply_unref(reply);
    }
    gbinder_client_unref(client);
    return chain;
}

static gboolean hidl_add(struct registry *registry, GBinderRemoteRequest *request,
                         GBinderReader *reader, gboolean with_chain)
{
    const char *instance = gbinder_reader_read_hidl_string_c(reader);
    GBinderRemoteObject *object = gbinder_reader_read_object(reader);
    gboolean added = FALSE;
    if (may_register(request) && valid_name(instance) && object) {
        char **chain = with_chain ? gbinder_reader_read_hidl_string_vec(reader) : NULL;
        if (!with_chain && gbinder_reader_at_end(reader))
            chain = fetch_chain(object);
        if (chain && gbinder_reader_at_end(reader)) {
            GPtrArray *keys = g_ptr_array_new_with_free_func(g_free);
            for (char **iface = chain; *iface; ++iface) {
                if (!valid_iface(*iface) || keys->len >= 32) {
                    g_ptr_array_set_size(keys, 0);
                    break;
                }
                if (strcmp(*iface, BASE) && !g_strv_contains((const char *const *)hidl_interfaces, *iface))
                    g_ptr_array_add(keys, g_strdup_printf("%s/%s", *iface, instance));
            }
            added = publish(registry, object, gbinder_remote_request_sender_euid(request), 0, keys);
            g_ptr_array_unref(keys);
        }
        g_strfreev(chain);
    }
    gbinder_remote_object_unref(object);
    return added;
}

static gboolean hidl_declared(struct registry *registry, const char *iface, const char *instance,
                              const char *key)
{
    if (g_hash_table_contains(registry->declared, key))
        return TRUE;

    // VINTF permits a declared higher minor version of this same interface.
    const char *requested_minor = strchr(iface, '@');
    requested_minor = requested_minor ? strchr(requested_minor, '.') : NULL;
    if (!requested_minor)
        return FALSE;
    char *end;
    guint64 minimum = g_ascii_strtoull(requested_minor + 1, &end, 10);
    if (strncmp(end, "::", 2))
        return FALSE;
    char *suffix = g_strdup_printf("%s/%s", end, instance);
    size_t prefix = (size_t)(requested_minor + 1 - iface);
    GHashTableIter iter;
    gpointer declared;
    gboolean found = FALSE;
    g_hash_table_iter_init(&iter, registry->declared);
    while (g_hash_table_iter_next(&iter, &declared, NULL)) {
        const char *name = declared;
        if (!strncmp(name, iface, prefix) && g_ascii_strtoull(name + prefix, &end, 10) >= minimum &&
            !strcmp(end, suffix)) {
            found = TRUE;
            break;
        }
    }
    g_free(suffix);
    return found;
}

static gboolean hidl_dispatch(GBinderLocalObject *manager, GBinderRemoteRequest *request, guint code,
                              GBinderReader *reader, GBinderWriter *writer, struct registry *registry)
{
    switch (code) {
    case H_GET:
    case H_TRANSPORT: {
        const char *iface = gbinder_reader_read_hidl_string_c(reader);
        const char *instance = gbinder_reader_read_hidl_string_c(reader);
        if (!valid_iface(iface) || !valid_name(instance) || !gbinder_reader_at_end(reader))
            return FALSE;
        gboolean self = !strcmp(instance, "default") &&
            g_strv_contains((const char *const *)hidl_interfaces, iface);
        char *key = g_strdup_printf("%s/%s", iface, instance);
        struct service *service = g_hash_table_lookup(registry->services, key);
        if (code == H_TRANSPORT)
            gbinder_writer_append_int8(writer, self || service || hidl_declared(registry, iface, instance, key));
        else if (self)
            gbinder_writer_append_local_object(writer, manager);
        else
            gbinder_writer_append_remote_object(writer, service ? service->object : NULL);
        g_free(key);
        return TRUE;
    }
    case H_ADD:
    case H_ADD_WITH_CHAIN:
        gbinder_writer_append_bool(writer, hidl_add(registry, request, reader, code == H_ADD_WITH_CHAIN));
        return TRUE;
    case H_LIST:
    case H_LIST_BY_INTERFACE:
        return hidl_list(writer, reader, registry->services, code == H_LIST_BY_INTERFACE);
    case H_MANIFEST:
        return hidl_list(writer, reader, registry->declared, TRUE);
    case H_SUBSCRIBE:
    case H_UNSUBSCRIBE: {
        const char *iface = gbinder_reader_read_hidl_string_c(reader);
        const char *instance = gbinder_reader_read_hidl_string_c(reader);
        GBinderRemoteObject *object = gbinder_reader_read_object(reader);
        gboolean success = gbinder_reader_at_end(reader) &&
            update_listener(registry, iface, instance, object, code == H_SUBSCRIBE);
        gbinder_writer_append_bool(writer, success);
        gbinder_remote_object_unref(object);
        return TRUE;
    }
    case H_DEBUG_DUMP:
        gbinder_writer_append_hidl_vec(writer, NULL, 0, 1);
        return TRUE;
    case H_PASSTHROUGH_CLIENT:
        return gbinder_reader_read_hidl_string_c(reader) && gbinder_reader_read_hidl_string_c(reader) &&
            gbinder_reader_at_end(reader);
    default:
        return FALSE;
    }
}

static gboolean aidl_dispatch(GBinderRemoteRequest *request, guint code, GBinderReader *reader,
                              GBinderWriter *writer, struct registry *registry)
{
    char *name = NULL;
    guint32 priority = 0;
    if (code == A_LIST) {
        if (!gbinder_reader_read_uint32(reader, &priority) || !gbinder_reader_at_end(reader))
            return FALSE;
    } else {
        name = gbinder_reader_read_string16(reader);
        if (!valid_name(name)) {
            g_free(name);
            return FALSE;
        }
    }

    gboolean valid = TRUE;
    switch (code) {
    case A_GET:
    case A_GET_WITH_METADATA:
    case A_CHECK: {
        struct service *service = g_hash_table_lookup(registry->services, name);
        valid = gbinder_reader_at_end(reader);
        // Android 15 retains legacy getService but checkService/getService2
        // return a Service union with its ServiceWithMetadata tag.
        gsize start = 0;
        if (code != A_GET) {
            gbinder_writer_append_int32(writer, 1); // Present union.
            gbinder_writer_append_int32(writer, 0); // ServiceWithMetadata tag.
            gbinder_writer_append_int32(writer, 1); // Present parcelable.
            start = gbinder_writer_bytes_written(writer);
            gbinder_writer_append_int32(writer, 0); // Parcelable size.
        }
        gbinder_writer_append_remote_object(writer, service ? service->object : NULL);
        if (code != A_GET) {
            gbinder_writer_append_int32(writer, 0); // Non-lazy service.
            gbinder_writer_overwrite_int32(writer, start, gbinder_writer_bytes_written(writer) - start);
        }
        break;
    }
    case A_ADD: {
        GBinderRemoteObject *object = gbinder_reader_read_object(reader);
        GPtrArray *keys = g_ptr_array_new();
        g_ptr_array_add(keys, name);
        valid = may_register(request) && gbinder_reader_read_int32(reader, NULL) &&
            gbinder_reader_read_uint32(reader, &priority) && gbinder_reader_at_end(reader) &&
            publish(registry, object, gbinder_remote_request_sender_euid(request), priority, keys);
        g_ptr_array_unref(keys);
        gbinder_remote_object_unref(object);
        break;
    }
    case A_LIST:
    case A_INSTANCES: {
        valid = gbinder_reader_at_end(reader);
        GPtrArray *names = list_names(code == A_LIST ? registry->services : registry->declared,
            name, priority);
        gbinder_writer_append_int32(writer, names->len);
        for (guint i = 0; i < names->len; ++i)
            gbinder_writer_append_string16(writer, names->pdata[i]);
        g_ptr_array_unref(names);
        break;
    }
    case A_DECLARED:
        valid = gbinder_reader_at_end(reader);
        gbinder_writer_append_int32(writer, g_hash_table_contains(registry->declared, name));
        break;
    case A_SUBSCRIBE:
    case A_UNSUBSCRIBE: {
        GBinderRemoteObject *object = gbinder_reader_read_object(reader);
        valid = gbinder_reader_at_end(reader) &&
            update_listener(registry, name, "", object, code == A_SUBSCRIBE);
        gbinder_remote_object_unref(object);
        break;
    }
    default:
        valid = FALSE;
        break;
    }

    g_free(name);
    return valid;
}

static GBinderLocalReply *transaction(GBinderLocalObject *manager, GBinderRemoteRequest *request,
                                     guint code, guint flags, int *status, void *data)
{
    struct registry *registry = data;
    const char *iface = gbinder_remote_request_interface(request);
    gboolean allowed = registry->hidl ?
        !g_strcmp0(iface, code < H_UNSUBSCRIBE ? H10 : code == H_UNSUBSCRIBE ? H11 : H12) :
        !g_strcmp0(iface, AIDL);
    *status = -EBADMSG;
    if (!allowed || (flags & GBINDER_TX_FLAG_ONEWAY))
        return NULL;

    GBinderReader reader;
    GBinderWriter writer;
    gbinder_remote_request_init_reader(request, &reader);
    GBinderLocalReply *reply = gbinder_local_object_new_reply(manager);
    gbinder_local_reply_init_writer(reply, &writer);
    gbinder_writer_append_int32(&writer, 0);
    gboolean handled = registry->hidl ?
        hidl_dispatch(manager, request, code, &reader, &writer, registry) :
        aidl_dispatch(request, code, &reader, &writer, registry);
    if (handled) {
        *status = 0;
        return reply;
    }
    gbinder_local_reply_unref(reply);
    return NULL;
}

static gboolean stop(gpointer loop)
{
    g_main_loop_quit(loop);
    return G_SOURCE_CONTINUE;
}

static gboolean read_declarations(struct registry *registry, const char *path)
{
    char *contents;
    GError *error = NULL;
    if (!g_file_get_contents(path, &contents, NULL, &error)) {
        fprintf(stderr, "%s\n", error->message);
        g_error_free(error);
        return FALSE;
    }

    char **lines = g_strsplit(contents, "\n", -1);
    for (char **line = lines; *line; ++line) {
        char *name = g_strstrip(*line);
        if (valid_name(name) && strchr(name, '/'))
            g_hash_table_add(registry->declared, g_strdup(name));
    }
    g_strfreev(lines);
    g_free(contents);
    return TRUE;
}

int main(int argc, char **argv)
{
    const char *program = strrchr(argv[0], '/');
    program = program ? program + 1 : argv[0];
    gboolean hidl = !strcmp(program, "hwservicemanager");
    struct stat node;
    if (argc != 3 || geteuid() || lstat(argv[1], &node) || !S_ISCHR(node.st_mode) || node.st_uid) {
        fputs("usage: hwservicemanager|servicemanager PRIVATE_BINDER DECLARATIONS\n", stderr);
        return 2;
    }

    struct registry registry = {
        .hidl = hidl,
        .services = g_hash_table_new_full(g_str_hash, g_str_equal, g_free, service_free),
        .declared = g_hash_table_new_full(g_str_hash, g_str_equal, g_free, NULL),
        .listeners = g_ptr_array_new_with_free_func(listener_free),
    };
    int rc = 1;
    GBinderIpc *ipc = gbinder_ipc_new(argv[1], hidl ? "hidl" : "aidl3");
    if (ipc && read_declarations(&registry, argv[2])) {
        GBinderLocalObject *manager = gbinder_local_object_new(ipc,
            hidl ? hidl_interfaces : aidl_interfaces, transaction, &registry);
        struct flat_binder_object context = {
            .hdr.type = BINDER_TYPE_BINDER,
            .binder = (binder_uintptr_t)manager,
            .flags = 0x7f | FLAT_BINDER_FLAG_ACCEPTS_FDS,
        };
        if (ioctl(gbinder_driver_fd(ipc->driver), BINDER_SET_CONTEXT_MGR_EXT, &context) < 0) {
            perror("BINDER_SET_CONTEXT_MGR_EXT");
        } else {
            GMainLoop *loop = g_main_loop_new(NULL, FALSE);
            guint term = g_unix_signal_add(SIGTERM, stop, loop);
            guint intr = g_unix_signal_add(SIGINT, stop, loop);
            g_print("marble_radio_binder=ready|domain=%s\n", hidl ? "hidl" : "aidl");
            g_main_loop_run(loop);
            g_source_remove(intr);
            g_source_remove(term);
            g_main_loop_unref(loop);
            rc = 0;
        }
        gbinder_local_object_drop(manager);
    }
    g_ptr_array_unref(registry.listeners);
    g_hash_table_unref(registry.services);
    g_hash_table_unref(registry.declared);
    gbinder_ipc_unref(ipc);
    return rc;
}
