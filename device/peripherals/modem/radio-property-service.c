#define _GNU_SOURCE
#include <ctype.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <linux/futex.h>
#include <stdbool.h>
#include <stdatomic.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <sys/time.h>
#include <sys/un.h>
#include <unistd.h>

enum {
    AREA_SIZE = 128 * 1024, VALUE_SIZE = 92,
    SET_PROPERTY = 0x00020001, INVALID_VALUE = 0x14,
    PERMISSION_DENIED = 0x18, SET_FAILED = 0x24,
};

struct area {
    uint32_t used;
    _Atomic uint32_t serial;
    uint32_t magic, version;
    uint32_t reserved[28];
    char data[];
};

struct node {
    uint32_t length;
    _Atomic uint32_t property, left, right, children;
    char name[];
};

struct property {
    _Atomic uint32_t serial;
    char value[VALUE_SIZE];
    char name[];
};

_Static_assert(offsetof(struct area, data) == 128, "Bionic property area header");
_Static_assert(sizeof(struct node) == 20, "Bionic property trie node");
_Static_assert(sizeof(struct property) == 96, "Bionic property entry");

static struct area *area;

static uint32_t reserve(size_t size)
{
    size = (size + 3) & ~(size_t)3;
    if (area->used + size > AREA_SIZE - sizeof(*area)) return 0;
    uint32_t offset = area->used;
    area->used += size;
    return offset;
}

static struct node *find_child(struct node *parent, const char *name, size_t length)
{
    _Atomic uint32_t *link = &parent->children;
    for (;;) {
        uint32_t offset = atomic_load_explicit(link, memory_order_relaxed);
        if (!offset) break;
        struct node *child = (struct node *)(area->data + offset);
        int order = length < child->length ? -1 : length > child->length ? 1 :
            memcmp(name, child->name, length);
        if (!order) return child;
        link = order < 0 ? &child->left : &child->right;
    }
    uint32_t offset = reserve(sizeof(struct node) + length + 1);
    if (!offset) return NULL;
    struct node *child = (struct node *)(area->data + offset);
    child->length = length;
    memcpy(child->name, name, length);
    atomic_store_explicit(link, offset, memory_order_release);
    return child;
}

static bool set_property(const char *name, const char *value, size_t length)
{
    struct node *node = (struct node *)area->data;
    const char *token = name;
    do {
        size_t extent = strcspn(token, ".");
        node = find_child(node, token, extent);
        if (!node) return false;
        token += extent;
    } while (*token++);

    uint32_t offset = atomic_load_explicit(&node->property, memory_order_relaxed);
    if (!offset) {
        offset = reserve(sizeof(struct property) + strlen(name) + 1);
        if (!offset) return false;
        struct property *property = (struct property *)(area->data + offset);
        strcpy(property->name, name);
        memcpy(property->value, value, length + 1);
        atomic_store_explicit(&property->serial, (uint32_t)length << 24, memory_order_relaxed);
        atomic_store_explicit(&node->property, offset, memory_order_release);
    } else {
        struct property *property = (struct property *)(area->data + offset);
        uint32_t serial = atomic_load_explicit(&property->serial, memory_order_relaxed);
        memcpy(area->data + sizeof(struct node), property->value, (serial >> 24) + 1);
        atomic_store_explicit(&property->serial, serial | 1, memory_order_release);
        atomic_thread_fence(memory_order_release);
        memcpy(property->value, value, length + 1);
        atomic_store_explicit(&property->serial,
            ((uint32_t)length << 24) | (((serial | 1) + 1) & 0xffffff), memory_order_release);
        syscall(SYS_futex, &property->serial, FUTEX_WAKE, INT_MAX, NULL, NULL, 0);
    }
    atomic_fetch_add_explicit(&area->serial, 1, memory_order_release);
    syscall(SYS_futex, &area->serial, FUTEX_WAKE, INT_MAX, NULL, NULL, 0);
    return true;
}

static bool receive(int fd, void *data, size_t size)
{
    if (!size) return true;
    return recv(fd, data, size, MSG_WAITALL) == (ssize_t)size;
}

static bool receive_string(int fd, char *data, size_t capacity, uint32_t *size)
{
    if (!receive(fd, size, sizeof(*size)) || *size >= capacity || !receive(fd, data, *size)) return false;
    data[*size] = '\0';
    return memchr(data, '\0', *size) == NULL;
}

static bool allowed(const char *name, uid_t uid)
{
    if (uid == 1000)
        return !strcmp(name, "hwservicemanager.ready") || !strcmp(name, "servicemanager.ready") ||
               !strcmp(name, "hwservicemanager.disabled");
    if (uid == 1001)
        return !strncmp(name, "vendor.radio.", sizeof("vendor.radio.") - 1) ||
               !strncmp(name, "persist.radio.", sizeof("persist.radio.") - 1) ||
               !strncmp(name, "persist.vendor.radio.", sizeof("persist.vendor.radio.") - 1) ||
               !strncmp(name, "persist.vendor.data.", sizeof("persist.vendor.data.") - 1) ||
               !strncmp(name, "gsm.", sizeof("gsm.") - 1);
    return false;
}

static uint32_t handle(int fd)
{
    const struct timeval timeout = {.tv_sec = 2};
    struct ucred credentials;
    socklen_t size = sizeof(credentials);
    if (getsockopt(fd, SOL_SOCKET, SO_PEERCRED, &credentials, &size) < 0)
        return PERMISSION_DENIED;
    if (setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, sizeof(timeout)) < 0) return SET_FAILED;
    uint32_t command, length;
    char name[128], value[VALUE_SIZE];
    if (!receive(fd, &command, sizeof(command)) || command != SET_PROPERTY ||
        !receive_string(fd, name, sizeof(name), &length) || !receive_string(fd, value, sizeof(value), &length))
        return INVALID_VALUE;
    size_t name_length = strlen(name);
    if (!name_length || name[0] == '.' || name[name_length - 1] == '.' ||
        strstr(name, "..") ||
        strspn(name, "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_.-") != name_length)
        return INVALID_VALUE;
    if (!allowed(name, credentials.uid)) {
        fprintf(stderr, "marble_radio_property=denied|name=%s\n", name);
        return PERMISSION_DENIED;
    }
    if (!set_property(name, value, length)) return SET_FAILED;
    fprintf(stderr, "marble_radio_property=updated|name=%s|length=%u\n", name, length);
    return 0;
}

static bool open_area(const char *path, bool create)
{
    int flags = O_RDWR | O_NOFOLLOW | O_CLOEXEC;
    if (create) flags |= O_CREAT | O_EXCL;
    int fd = open(path, flags, 0600);
    if (fd < 0) return false;
    struct stat status;
    if ((create && ftruncate(fd, AREA_SIZE) < 0) || fstat(fd, &status) < 0 ||
            !S_ISREG(status.st_mode) || status.st_size != AREA_SIZE) {
        close(fd);
        return false;
    }
    area = mmap(NULL, AREA_SIZE, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    close(fd);
    if (area == MAP_FAILED) return false;
    if (create) {
        area->magic = 0x504f5250;
        area->version = 0xfc6ed0ab;
        area->used = sizeof(struct node) + VALUE_SIZE;
    }
    return area->magic == 0x504f5250 && area->version == 0xfc6ed0ab &&
        area->used >= sizeof(struct node) + VALUE_SIZE && area->used <= AREA_SIZE - sizeof(*area);
}

static bool import_build_properties(const char *path)
{
    static const char *const keys[] = {
        "ro.build.version.sdk", "ro.vendor.build.version.sdk", "ro.product.first_api_level",
        "ro.vendor.api_level", "ro.vndk.version", "ro.board.api_level",
        "ro.product.vendor.brand", "ro.product.vendor.name", "ro.vendor.use_data_netmgrd",
        "persist.vendor.data.mode", "persist.vendor.radio.apm_sim_not_pwdn",
        "persist.vendor.radio.custom_ecc", "persist.vendor.radio.dynamic_sar",
        "persist.vendor.radio.ecc_cloud", "persist.vendor.radio.enableadvancedscan",
        "persist.vendor.radio.procedure_bytes", "persist.vendor.radio.sib16_support",
        "ro.telephony.default_network", "ro.vendor.radio.build_profile", "vendor.rild.libpath",
    };
    FILE *file = fopen(path, "r");
    if (!file) return false;
    char *line = NULL;
    size_t capacity = 0;
    bool ok = true;
    while (ok && getline(&line, &capacity, file) >= 0) {
        char *value = strchr(line, 61);
        if (!value) continue;
        *value++ = 0;
        value[strcspn(value, "\r\n")] = 0;
        for (size_t i = 0; i < sizeof(keys)/sizeof(*keys); ++i) {
            if (strcmp(line, keys[i]) == 0) {
                size_t length = strlen(value);
                ok = length < VALUE_SIZE && set_property(keys[i], value, length);
                break;
            }
        }
    }
    ok = ok && !ferror(file);
    free(line);
    fclose(file);
    return ok;
}

static char *trim(char *value)
{
    while (isspace((unsigned char)*value)) ++value;
    char *end = value + strlen(value);
    while (end > value && isspace((unsigned char)end[-1])) --end;
    *end = '\0';
    return value;
}

static bool import_boot_assignment(char *assignment)
{
    static const char *const names[] = {"hwc", "hwlevel", "hwversion", "hardware.revision"};
    char *value = strchr(assignment, '=');
    if (!value) return true;
    *value++ = '\0';
    const char *name = trim(assignment);
    const char prefix[] = "androidboot.";
    if (strncmp(name, prefix, sizeof(prefix) - 1)) return true;
    name += sizeof(prefix) - 1;
    for (size_t i = 0; i < sizeof(names) / sizeof(*names); ++i) {
        if (strcmp(name, names[i])) continue;
        value = trim(value);
        size_t length = strlen(value);
        if (length >= 2 && value[0] == '"' && value[length - 1] == '"') {
            value[--length] = '\0';
            ++value;
            --length;
        }
        if (!length || length >= VALUE_SIZE ||
            strspn(value, "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_.-") != length)
            return true;
        char property[sizeof("ro.boot.hardware.revision")];
        snprintf(property, sizeof(property), "ro.boot.%s", name);
        return set_property(property, value, length);
    }
    return true;
}

static bool import_boot_properties(const char *path, bool bootconfig)
{
    FILE *file = fopen(path, "r");
    if (!file) return errno == ENOENT;
    char *line = NULL;
    size_t capacity = 0;
    bool ok = true;
    while (ok && getline(&line, &capacity, file) >= 0) {
        if (bootconfig) {
            ok = import_boot_assignment(line);
        } else {
            char *next;
            for (char *token = strtok_r(line, " \t\r\n", &next); token && ok;
                 token = strtok_r(NULL, " \t\r\n", &next))
                ok = import_boot_assignment(token);
        }
    }
    ok = ok && !ferror(file);
    free(line);
    fclose(file);
    return ok;
}

static int seed(const char *path, const char *system, const char *vendor,
                const char *cmdline, const char *bootconfig)
{
    static const struct {
        const char *name, *value;
    } properties[] = {
        {"ro.property_service.version", "2"}, {"hwservicemanager.ready", "true"},
        {"ro.product.vendor.device", "marble"}, {"ro.baseband", "msm"},
        {"ro.product.board", "taro"}, {"ro.board.platform", "taro"},
        {"ro.hardware", "qcom"}, {"ro.product.device", "marble"},
        {"ro.product.manufacturer", "Xiaomi"}, {"ro.product.model", "23049RAD8C"},
        {"ro.boot.hardware", "qcom"}, {"ro.boot.hardware.sku", "marble"},
        {"ro.boot.product.hardware.sku", "marble"}, {"ro.boot.hwc", "CN"},
        {"ro.boot.hwlevel", "MP"}, {"persist.radio.multisim.config", "dsds"}, {"ro.boot.slot_suffix", "_b"},
        {"ro.vendor.ril.mbn_copy_completed", "1"},
    };
    if (!open_area(path, true)) return 1;
    for (size_t i = 0; i < sizeof(properties) / sizeof(*properties); ++i) {
        if (!set_property(properties[i].name, properties[i].value, strlen(properties[i].value))) return 1;
    }
    if (!import_build_properties(system) || !import_build_properties(vendor) ||
        !import_boot_properties(cmdline, false) || !import_boot_properties(bootconfig, true))
        return 1;
    return munmap(area, AREA_SIZE) < 0;
}

int main(int argc, char **argv)
{
    if ((argc == 5 || argc == 7) && strcmp(argv[1], "--seed") == 0)
        return seed(argv[2], argv[3], argv[4],
                    argc == 7 ? argv[5] : "/proc/cmdline",
                    argc == 7 ? argv[6] : "/proc/bootconfig");
    struct sockaddr_un socket_address = {.sun_family = AF_UNIX};
    if (argc != 3 || strlen(argv[2]) >= sizeof(socket_address.sun_path)) return 2;
    if (!open_area(argv[1], false)) return 1;
    strcpy(socket_address.sun_path, argv[2]);
    umask(0111);
    int listener = socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
    if (listener < 0 || bind(listener, (struct sockaddr *)&socket_address, sizeof(socket_address)) < 0 ||
        listen(listener, 8) < 0) {
        perror("radio property socket");
        return 1;
    }
    fprintf(stderr, "marble_radio_property_service=ready\n");
    for (;;) {
        int client = accept4(listener, NULL, NULL, SOCK_CLOEXEC);
        if (client < 0 && errno == EINTR) continue;
        if (client < 0) return 1;
        uint32_t result = handle(client);
        send(client, &result, sizeof(result), MSG_NOSIGNAL);
        close(client);
    }
}
