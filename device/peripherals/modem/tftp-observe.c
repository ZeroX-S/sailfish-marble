/* Loaded only into the stock Bionic TFTP process in its private chroot. */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <linux/qrtr.h>
#include <stdio.h>
#include <sys/socket.h>
#include <unistd.h>

/* Bionic's errno accessor. Link without glibc or its symbol versions. */
extern int *__errno(void);

static ssize_t (*stock_recvfrom)(int, void *, size_t, int, struct sockaddr *, socklen_t *);
static ssize_t (*stock_sendto)(int, const void *, size_t, int, const struct sockaddr *, socklen_t);
static ssize_t (*stock_sendto_chk)(int, const void *, size_t, size_t, int,
                                   const struct sockaddr *, socklen_t);

__attribute__((constructor))
static void start_observer(void)
{
    stock_recvfrom = (typeof(stock_recvfrom))dlsym(RTLD_NEXT, "recvfrom");
    stock_sendto = (typeof(stock_sendto))dlsym(RTLD_NEXT, "sendto");
    stock_sendto_chk = (typeof(stock_sendto_chk))dlsym(RTLD_NEXT, "__sendto_chk");
    if (!stock_recvfrom || !stock_sendto || !stock_sendto_chk) {
        static const char error[] = "marble_tftp_observer=unavailable\n";
        (void)write(STDERR_FILENO, error, sizeof(error) - 1);
        _exit(1);
    }
    static const char ready[] = "marble_tftp_observer=ready\n";
    (void)write(STDERR_FILENO, ready, sizeof(ready) - 1);
}

static const struct sockaddr_qrtr *qrtr_peer(const struct sockaddr *addr, socklen_t size)
{
    if (!addr || size < sizeof(struct sockaddr_qrtr) || addr->sa_family != AF_QIPCRTR)
        return NULL;
    const struct sockaddr_qrtr *peer = (const struct sockaddr_qrtr *)addr;
    return peer->sq_port == QRTR_PORT_CTRL ? NULL : peer;
}

static unsigned int local_port(int fd)
{
    struct sockaddr_qrtr local;
    socklen_t size = sizeof(local);
    if (getsockname(fd, (struct sockaddr *)&local, &size) ||
        size != sizeof(local) || local.sq_family != AF_QIPCRTR)
        return 0;
    return local.sq_port;
}

/* Escape control and non-ASCII bytes reversibly. Read only the first TFTP field. */
static void log_field(const char *prefix, const unsigned char *field, size_t size, size_t limit)
{
    char line[128 + 4 * 4096];
    const char hex[] = "0123456789abcdef";
    size_t out = 0, i = 0;
    while (prefix[out] && out < 95) {
        line[out] = prefix[out];
        ++out;
    }
    line[out++] = '"';
    for (; i < size && i < limit && field[i]; ++i) {
        const unsigned char c = field[i];
        if (c >= 0x20 && c <= 0x7e && c != '"' && c != '\\') {
            line[out++] = (char)c;
        } else {
            line[out++] = '\\';
            line[out++] = 'x';
            line[out++] = hex[c >> 4];
            line[out++] = hex[c & 15];
        }
    }
    line[out++] = '"';
    if (i == size || field[i] != 0) {
        const char *state = i == limit ? " truncated=1" : " unterminated=1";
        while (*state) line[out++] = *state++;
    }
    line[out++] = '\n';
    (void)write(STDERR_FILENO, line, out);
}

ssize_t recvfrom(int fd, void *buffer, size_t size, int flags,
                 struct sockaddr *remote, socklen_t *remote_size)
{
    const socklen_t capacity = remote && remote_size ? *remote_size : 0;
    ssize_t result = stock_recvfrom(fd, buffer, size, flags, remote, remote_size);
    const unsigned char *pkt = buffer;
    if (result < 2 || size < 2 || capacity < sizeof(struct sockaddr_qrtr) ||
        flags & MSG_PEEK || pkt[0] != 0 || (pkt[1] != 1 && pkt[1] != 2))
        return result;
    const struct sockaddr_qrtr *peer = qrtr_peer(remote, *remote_size);
    if (!peer) return result;

    int saved_errno = *__errno();
    char prefix[96];
    int len = snprintf(prefix, sizeof(prefix), "marble_tftp_request %s %u %u %u path=",
                       pkt[1] == 1 ? "rrq" : "wrq", peer->sq_node, peer->sq_port, local_port(fd));
    size_t copied = (size_t)result < size ? (size_t)result : size;
    if (len > 0 && (size_t)len < sizeof(prefix)) log_field(prefix, pkt + 2, copied - 2, 4096);
    *__errno() = saved_errno;
    return result;
}

static void log_send(int fd, const unsigned char *pkt, ssize_t sent,
                     const struct sockaddr *remote, socklen_t remote_size)
{
    if (sent < 2 || pkt[0] != 0) return;
    int saved_errno = *__errno();
    struct sockaddr_qrtr connected;
    if (!remote) {
        remote_size = sizeof(connected);
        if (getpeername(fd, (struct sockaddr *)&connected, &remote_size) == 0)
            remote = (struct sockaddr *)&connected;
    }
    const struct sockaddr_qrtr *peer = qrtr_peer(remote, remote_size);
    if (!peer) {
        *__errno() = saved_errno;
        return;
    }
    char line[96];
    int len;
    if (pkt[1] == 5 && sent >= 4) {
        unsigned int code = ((unsigned int)pkt[2] << 8) | pkt[3];
        len = snprintf(line, sizeof(line), "marble_tftp_error %u %u %u code=%u message=",
                       peer->sq_node, peer->sq_port, local_port(fd), code);
        if (len > 0 && (size_t)len < sizeof(line)) log_field(line, pkt + 4, (size_t)sent - 4, 512);
    } else if (pkt[1] == 6 || (sent >= 4 &&
               ((pkt[1] == 3 && pkt[2] == 0 && pkt[3] == 1) ||
                (pkt[1] == 4 && pkt[2] == 0 && pkt[3] == 0)))) {
        /* One summary at the start of each transfer, including retries. No file bytes. */
        const char *type = pkt[1] == 6 ? "oack" : (pkt[1] == 3 ? "data1" : "ack0");
        len = snprintf(line, sizeof(line), "marble_tftp_progress %s %u %u %u bytes=%zu\n",
                       type, peer->sq_node, peer->sq_port, local_port(fd), (size_t)sent);
        if (len > 0 && (size_t)len < sizeof(line)) (void)write(STDERR_FILENO, line, (size_t)len);
    }
    *__errno() = saved_errno;
}

ssize_t sendto(int fd, const void *buffer, size_t size, int flags,
               const struct sockaddr *remote, socklen_t remote_size)
{
    ssize_t result = stock_sendto(fd, buffer, size, flags, remote, remote_size);
    log_send(fd, buffer, result, remote, remote_size);
    return result;
}

/* Stock tftp_server imports both the normal and fortified Bionic entry points. */
ssize_t __sendto_chk(int fd, const void *buffer, size_t size, size_t capacity, int flags,
                     const struct sockaddr *remote, socklen_t remote_size)
{
    ssize_t result = stock_sendto_chk(fd, buffer, size, capacity, flags, remote, remote_size);
    log_send(fd, buffer, result, remote, remote_size);
    return result;
}
