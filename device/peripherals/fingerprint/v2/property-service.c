#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <linux/futex.h>
#include <signal.h>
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

static uint32_t handle(int fd)
{
    const struct timeval timeout = {.tv_sec = 2};
    struct ucred credentials;
    socklen_t size = sizeof(credentials);
    if (getsockopt(fd, SOL_SOCKET, SO_PEERCRED, &credentials, &size) < 0 || credentials.uid != 1000)
        return PERMISSION_DENIED;
    if (setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, sizeof(timeout)) < 0) return SET_FAILED;
    uint32_t command, length;
    char name[128], value[VALUE_SIZE];
    if (!receive(fd, &command, sizeof(command)) || command != SET_PROPERTY ||
        !receive_string(fd, name, sizeof(name), &length) || !receive_string(fd, value, sizeof(value), &length))
        return INVALID_VALUE;
    if (strspn(name, "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_.-") != strlen(name))
        return INVALID_VALUE;
    if (!strcmp(name, "vendor.sys.listeners.registered") && !strcmp(value, "true")) {
        if (!set_property(name, value, length)) return SET_FAILED;
        int fd = open("/run/marble-fingerprint/listeners-ready", O_CREAT | O_WRONLY | O_NOFOLLOW | O_CLOEXEC, 0400);
        if (fd < 0) return SET_FAILED;
        close(fd);
        fputs("qseecomd listener registration reported\n", stderr);
        return 0;
    }
    if (strcmp(name, "persist.vendor.sys.fp.vendor") ||
        (strcmp(value, "goodix") && strcmp(value, "none"))) return PERMISSION_DENIED;
    if (!set_property(name, value, length)) return SET_FAILED;
    const char *receipt = "/run/marble-fingerprint/backend-goodix";
    if (!strcmp(value, "goodix")) {
        int out = open(receipt, O_CREAT | O_NOFOLLOW | O_CLOEXEC | O_WRONLY, 0400);
        if (out < 0) return SET_FAILED;
        close(out);
    } else if (unlink(receipt) < 0 && errno != ENOENT) return SET_FAILED;
    fprintf(stderr, "fingerprint backend selection: %s\n", value);
    return 0;
}

int main(int argc, char **argv)
{
    struct sockaddr_un socket_address = {.sun_family = AF_UNIX};
    if (argc != 3 || strlen(argv[2]) >= sizeof(socket_address.sun_path)) return 2;
    int fd = open(argv[1], O_RDWR | O_NOFOLLOW | O_CLOEXEC);
    struct stat status;
    if (fd < 0 || fstat(fd, &status) < 0 || !S_ISREG(status.st_mode) || status.st_size != AREA_SIZE) return 1;
    area = mmap(NULL, AREA_SIZE, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    close(fd);
    if (area == MAP_FAILED || area->magic != 0x504f5250 || area->version != 0xfc6ed0ab ||
        area->used < sizeof(struct node) + VALUE_SIZE || area->used > AREA_SIZE - sizeof(*area)) return 1;
    strcpy(socket_address.sun_path, argv[2]);
    umask(0177);
    int listener = socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
    if (listener < 0 || bind(listener, (struct sockaddr *)&socket_address, sizeof(socket_address)) < 0 ||
        chown(argv[2], 1000, 1000) < 0 || listen(listener, 8) < 0) {
        perror("fingerprint property socket");
        return 1;
    }
    fprintf(stderr, "fingerprint_property_service=ready\n");
    for (;;) {
        int client = accept4(listener, NULL, NULL, SOCK_CLOEXEC);
        if (client < 0 && errno == EINTR) continue;
        if (client < 0) return 1;
        uint32_t result = handle(client);
        send(client, &result, sizeof(result), MSG_NOSIGNAL);
        close(client);
    }
}
