// SPDX-License-Identifier: MIT
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/prctl.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <unistd.h>

#define IPC_PATH "/run/marble-droidmedia-ipc-audit/codec"
#define REQUIRED_SEALS (F_SEAL_WRITE | F_SEAL_SHRINK | F_SEAL_GROW | F_SEAL_SEAL)

static const char payload[] = "marble-droidmedia-ipc-audit/v1";
static const char request = 'M';

union ancillary {
    struct cmsghdr align;
    char bytes[CMSG_SPACE(sizeof(int))];
};

static void require(int ok, const char *description)
{
    if (!ok) {
        fprintf(stderr, "ipc_audit_error=%s|errno=%d\n", description, errno);
        exit(EXIT_FAILURE);
    }
}

static struct ucred peer(int s)
{
    struct ucred credentials;
    socklen_t size = sizeof credentials;
    require(getsockopt(s, SOL_SOCKET, SO_PEERCRED, &credentials, &size) == 0 &&
            size == sizeof credentials, "SO_PEERCRED");
    return credentials;
}

static void serve(void)
{
    int s = STDIN_FILENO;
    struct ucred client = peer(s);
    require(client.uid == 100000, "Sailfish default user");
    char input[2];
    require(recv(s, input, sizeof input, 0) == 1 && input[0] == request, "request packet");

    int fd = memfd_create("marble-ipc-audit", MFD_CLOEXEC | MFD_ALLOW_SEALING);
    require(fd >= 0, "memfd_create");
    require(write(fd, payload, sizeof payload) == sizeof payload, "write memfd");
    require(fcntl(fd, F_ADD_SEALS, REQUIRED_SEALS) == 0, "seal memfd");

    union ancillary control = {0};
    char ok = 'Y';
    struct iovec iov = {.iov_base = &ok, .iov_len = 1};
    struct msghdr msg = {.msg_iov = &iov, .msg_iovlen = 1,
                         .msg_control = control.bytes, .msg_controllen = sizeof control.bytes};
    struct cmsghdr *cmsg = CMSG_FIRSTHDR(&msg);
    cmsg->cmsg_level = SOL_SOCKET;
    cmsg->cmsg_type = SCM_RIGHTS;
    cmsg->cmsg_len = CMSG_LEN(sizeof fd);
    memcpy(CMSG_DATA(cmsg), &fd, sizeof fd);
    require(sendmsg(s, &msg, MSG_NOSIGNAL) == 1, "send SCM_RIGHTS");
    close(fd);
    printf("ipc_audit_server=passed|peer_uid=%u|worker_uid=%u\n", client.uid, getuid());
}

static void check(void)
{
    // Assert Firejail's seccomp and no-new-privileges from the actual client.
    require(prctl(PR_GET_NO_NEW_PRIVS, 0, 0, 0, 0) == 1, "NoNewPrivs");
    require(prctl(PR_GET_SECCOMP, 0, 0, 0, 0) == 2, "seccomp filtering");
    struct sockaddr_un addr = {.sun_family = AF_UNIX, .sun_path = IPC_PATH};
    int s = socket(AF_UNIX, SOCK_SEQPACKET | SOCK_CLOEXEC, 0);
    require(s >= 0, "socket");
    require(connect(s, (struct sockaddr *)&addr, sizeof addr) == 0, "connect standard runtime path");
    require(peer(s).uid == 0, "systemd-owned listener");
    require(send(s, &request, 1, MSG_NOSIGNAL) == 1, "send request");

    union ancillary control = {0};
    char status;
    struct iovec iov = {.iov_base = &status, .iov_len = 1};
    struct msghdr msg = {.msg_iov = &iov, .msg_iovlen = 1,
                         .msg_control = control.bytes, .msg_controllen = sizeof control.bytes};
    require(recvmsg(s, &msg, MSG_CMSG_CLOEXEC) == 1 && status == 'Y' &&
            !(msg.msg_flags & (MSG_CTRUNC | MSG_TRUNC)), "receive SCM_RIGHTS");
    struct cmsghdr *cmsg = CMSG_FIRSTHDR(&msg);
    int fd;
    require(cmsg && cmsg->cmsg_level == SOL_SOCKET && cmsg->cmsg_type == SCM_RIGHTS &&
            cmsg->cmsg_len == CMSG_LEN(sizeof fd) && !CMSG_NXTHDR(&msg, cmsg), "ancillary header");
    memcpy(&fd, CMSG_DATA(cmsg), sizeof fd);

    struct stat file;
    require(fstat(fd, &file) == 0 && S_ISREG(file.st_mode) &&
            file.st_size == sizeof payload, "response length");
    int seals = fcntl(fd, F_GET_SEALS);
    require(seals >= 0 && (seals & REQUIRED_SEALS) == REQUIRED_SEALS, "response seals");
    const void *mapping = mmap(NULL, sizeof payload, PROT_READ, MAP_PRIVATE, fd, 0);
    require(mapping != MAP_FAILED && !memcmp(mapping, payload, sizeof payload), "response bytes");
    munmap((void *)mapping, sizeof payload);
    close(fd);
    close(s);
    printf("ipc_audit_client=passed|uid=%u|seccomp=2|nonewprivs=1|sealed_bytes=%zu\n",
           getuid(), sizeof payload);
}

int main(int argc, char **argv)
{
    if (argc == 2 && !strcmp(argv[1], "--server"))
        serve();
    else if (argc == 1)
        check();
    else
        return EXIT_FAILURE;
    return EXIT_SUCCESS;
}
