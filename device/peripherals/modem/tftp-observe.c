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

__attribute__((constructor))
static void start_observer(void)
{
    stock_recvfrom = (typeof(stock_recvfrom))dlsym(RTLD_NEXT, "recvfrom");
    if (!stock_recvfrom) {
        static const char error[] = "marble_tftp_observer=unavailable\n";
        (void)write(STDERR_FILENO, error, sizeof(error) - 1);
        _exit(1);
    }
    static const char ready[] = "marble_tftp_observer=ready\n";
    (void)write(STDERR_FILENO, ready, sizeof(ready) - 1);
}

ssize_t recvfrom(int fd, void *buffer, size_t size, int flags,
                 struct sockaddr *remote, socklen_t *remote_size)
{
    ssize_t result = stock_recvfrom(fd, buffer, size, flags, remote, remote_size);
    const unsigned char *pkt = buffer;
    if (result < 2 || size < 2 || !remote || !remote_size ||
        *remote_size != sizeof(struct sockaddr_qrtr) || remote->sa_family != AF_QIPCRTR ||
        flags & MSG_PEEK || pkt[0] != 0 || (pkt[1] != 1 && pkt[1] != 2))
        return result;

    const struct sockaddr_qrtr *peer = (const struct sockaddr_qrtr *)remote;
    if (peer->sq_port == QRTR_PORT_CTRL)
        return result;

    int saved_errno = *__errno();
    struct sockaddr_qrtr local;
    socklen_t local_size = sizeof(local);
    unsigned int local_port = 0;
    if (getsockname(fd, (struct sockaddr *)&local, &local_size) == 0 &&
        local_size == sizeof(local) && local.sq_family == AF_QIPCRTR)
        local_port = local.sq_port;
    char line[96];
    int len = snprintf(line, sizeof(line), "marble_tftp_request %s %u %u %u\n",
                       pkt[1] == 1 ? "rrq" : "wrq", peer->sq_node, peer->sq_port, local_port);
    if (len > 0 && (size_t)len < sizeof(line))
        (void)write(STDERR_FILENO, line, (size_t)len);
    *__errno() = saved_errno;
    return result;
}
