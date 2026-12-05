// SPDX-License-Identifier: MIT
#define _GNU_SOURCE
#include "wire.h"

#include <errno.h>
#include <fcntl.h>
#include <stdbool.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/time.h>
#include <sys/un.h>
#include <unistd.h>

#define CODEC_SEALS (F_SEAL_WRITE | F_SEAL_SHRINK | F_SEAL_GROW | F_SEAL_SEAL)

union control_buffer {
    struct cmsghdr align;
    unsigned char data[CMSG_SPACE(sizeof(int) * 4)];
};

int codec_connect(void)
{
    struct sockaddr_un address = {.sun_family = AF_UNIX, .sun_path = CODEC_SOCKET};
    int sock = socket(AF_UNIX, SOCK_SEQPACKET | SOCK_CLOEXEC, 0);
    if (sock < 0)
        return -errno;
    const struct timeval timeout = {.tv_sec = 5};
    if (setsockopt(sock, SOL_SOCKET, SO_RCVTIMEO, &timeout, sizeof timeout) == 0 &&
        setsockopt(sock, SOL_SOCKET, SO_SNDTIMEO, &timeout, sizeof timeout) == 0 &&
        connect(sock, (struct sockaddr *)&address, sizeof address) == 0) {
        struct ucred peer;
        socklen_t size = sizeof peer;
        if (getsockopt(sock, SOL_SOCKET, SO_PEERCRED, &peer, &size) == 0 &&
            size == sizeof peer && peer.uid == 0)
            return sock;
        close(sock);
        return -EACCES;
    }
    int result = -errno;
    close(sock);
    return result;
}

int codec_send(int sock, const struct codec_msg *msg, int fd)
{
    struct iovec iov = {.iov_base = (void *)msg, .iov_len = sizeof *msg};
    union control_buffer control = {0};
    struct msghdr header = {.msg_iov = &iov, .msg_iovlen = 1};
    if (fd >= 0) {
        header.msg_control = control.data;
        header.msg_controllen = CMSG_SPACE(sizeof fd);
        struct cmsghdr *cmsg = CMSG_FIRSTHDR(&header);
        cmsg->cmsg_level = SOL_SOCKET;
        cmsg->cmsg_type = SCM_RIGHTS;
        cmsg->cmsg_len = CMSG_LEN(sizeof fd);
        memcpy(CMSG_DATA(cmsg), &fd, sizeof fd);
    }
    ssize_t sent;
    do {
        sent = sendmsg(sock, &header, MSG_NOSIGNAL);
    } while (sent < 0 && errno == EINTR);
    return sent == sizeof *msg ? 0 : (sent < 0 ? -errno : -EIO);
}

int codec_recv(int sock, struct codec_msg *msg, int *fd)
{
    struct iovec iov = {.iov_base = msg, .iov_len = sizeof *msg};
    union control_buffer control = {0};
    struct msghdr header = {.msg_iov = &iov, .msg_iovlen = 1,
                            .msg_control = control.data, .msg_controllen = sizeof control.data};
    ssize_t received;
    do {
        received = recvmsg(sock, &header, MSG_CMSG_CLOEXEC);
    } while (received < 0 && errno == EINTR);
    *fd = -1;
    if (received < 0)
        return -errno;
    if (!received && !CMSG_FIRSTHDR(&header))
        return -EPIPE;
    /* Even an empty seqpacket can transfer descriptors. The validation
     * and cleanup below own every descriptor installed by recvmsg. */
    bool valid = received == sizeof *msg && !(header.msg_flags & (MSG_TRUNC | MSG_CTRUNC));
    for (struct cmsghdr *c = CMSG_FIRSTHDR(&header); c; c = CMSG_NXTHDR(&header, c)) {
        if (c->cmsg_level != SOL_SOCKET || c->cmsg_type != SCM_RIGHTS ||
            c->cmsg_len < CMSG_LEN(sizeof(int))) {
            valid = false;
            continue;
        }
        size_t count = (c->cmsg_len - CMSG_LEN(0)) / sizeof(int);
        for (size_t i = 0; i < count; i++) {
            int candidate;
            memcpy(&candidate, CMSG_DATA(c) + i * sizeof candidate, sizeof candidate);
            if (*fd < 0)
                *fd = candidate;
            else {
                close(candidate);
                valid = false;
            }
        }
    }
    if (!valid || msg->magic != CODEC_MAGIC || msg->size > CODEC_MAX_DATA ||
        (msg->size != 0) != (*fd >= 0)) {
        if (*fd >= 0)
            close(*fd);
        *fd = -1;
        return -EPROTO;
    }
    if (*fd >= 0) {
        struct stat file;
        int seals = fcntl(*fd, F_GET_SEALS);
        if (seals < 0 || (seals & CODEC_SEALS) != CODEC_SEALS ||
            fstat(*fd, &file) < 0 || !S_ISREG(file.st_mode) || file.st_size != msg->size) {
            close(*fd);
            *fd = -1;
            return -EPROTO;
        }
    }
    return 0;
}

int codec_memfd(const void *data, size_t size)
{
    if (!size || size > CODEC_MAX_DATA || !data)
        return -EINVAL;
    int fd = memfd_create("marble-codec", MFD_CLOEXEC | MFD_ALLOW_SEALING);
    if (fd < 0)
        return -errno;
    const uint8_t *bytes = data;
    while (size) {
        ssize_t n = write(fd, bytes, size);
        if (n < 0 && errno == EINTR)
            continue;
        if (n <= 0)
            goto failed;
        bytes += n;
        size -= n;
    }
    if (fcntl(fd, F_ADD_SEALS, CODEC_SEALS) < 0)
        goto failed;
    return fd;

failed:
    {
        int error = errno ? -errno : -EIO;
        close(fd);
        return error;
    }
}

int codec_exchange(int sock, struct codec_msg *msg, int input, int *output)
{
    msg->magic = CODEC_MAGIC;
    uint32_t op = msg->op;
    *output = -1;
    int result = codec_send(sock, msg, input);
    if (!result)
        result = codec_recv(sock, msg, output);
    if (!result && (msg->op != op || ((msg->flags & CODEC_EOS) && msg->size)))
        result = -EPROTO;
    if (!result)
        result = msg->status;
    if (result && *output >= 0) {
        close(*output);
        *output = -1;
    }
    return result;
}
