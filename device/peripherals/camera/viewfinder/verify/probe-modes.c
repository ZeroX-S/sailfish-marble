#define _GNU_SOURCE
#include "../camera-wire.h"
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/socket.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

static unsigned char payload[MARBLE_MAX_FRAME + 1];

static void fail(const char *reason)
{
    fprintf(stderr, "fixture_mode_check=failed|reason=%s|errno=%d\n", reason, errno);
    exit(1);
}

static void read_exact(int fd, void *data, size_t bytes)
{
    unsigned char *p = data;
    while (bytes) {
        ssize_t n = read(fd, p, bytes);
        if (n < 0 && errno == EINTR) continue;
        if (n <= 0) fail("read");
        p += n;
        bytes -= (size_t)n;
    }
}

static void expect(int fd, char expected)
{
    char actual;
    read_exact(fd, &actual, 1);
    if (actual != expected) fail("tag");
}

static void handoff(int control, int client)
{
    char tag = 'C';
    struct iovec body = {.iov_base = &tag, .iov_len = 1};
    union {
        struct cmsghdr align;
        char data[CMSG_SPACE(sizeof(int))];
    } ancillary = {0};
    struct msghdr msg = {.msg_iov = &body, .msg_iovlen = 1,
        .msg_control = ancillary.data, .msg_controllen = sizeof(ancillary.data)};
    struct cmsghdr *cmsg = CMSG_FIRSTHDR(&msg);
    cmsg->cmsg_level = SOL_SOCKET;
    cmsg->cmsg_type = SCM_RIGHTS;
    cmsg->cmsg_len = CMSG_LEN(sizeof(int));
    *(int *)CMSG_DATA(cmsg) = client;
    if (sendmsg(control, &msg, MSG_NOSIGNAL) != 1) fail("handoff");
}

int main(int argc, char **argv)
{
    if (argc != 2) return 2;
    const int fallback = argv[1][0] == 'f';
    alarm(20);
    int fds[2];
    if (socketpair(AF_UNIX, SOCK_SEQPACKET | SOCK_CLOEXEC, 0, fds)) fail("control");
    pid_t pid = fork();
    if (pid < 0) fail("fork");
    if (!pid) {
        close(fds[0]);
        if (dup2(fds[1], 3) != 3) _exit(2);
        close(fds[1]);
        if (fallback) setenv("FIXTURE_VGA_ONLY", "1", 1);
        setenv("ANDROID_I18N_ROOT", "/system", 1);
        setenv("MARBLE_CAMERA_DAEMON", "1", 1);
        setenv("LD_LIBRARY_PATH", "/vendor/lib64:/system/lib64/bootstrap", 1);
        execlp("chroot", "chroot", "/fixture-android", "/system/bin/bootstrap/linker64", "/probe", NULL);
        _exit(127);
    }
    close(fds[1]);
    expect(fds[0], 'R');
    for (unsigned mode = 0; mode < MARBLE_MODE_COUNT; ++mode) {
        for (int camera = 0; camera < 2; ++camera) {
            int clients[2];
            if (socketpair(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0, clients)) fail("client");
            int flags = fcntl(clients[1], F_GETFL);
            if (flags < 0 || fcntl(clients[1], F_SETFL, flags | O_NONBLOCK)) fail("nonblocking");
            handoff(fds[0], clients[1]);
            close(clients[1]);
            char request[] = {'M', '0' + camera, 'a' + mode};
            if (write(clients[0], request, sizeof(request)) != sizeof(request)) fail("write");
            unsigned actual = fallback ? 0 : mode;
            expect(clients[0], 'a' + actual);
            struct marble_mode expected = marble_modes[actual];
            size_t luma = (size_t)expected.width * expected.height;
            size_t bytes = luma * 3 / 2;
            for (unsigned frame = 0; frame < 3; ++frame) {
                read_exact(clients[0], payload, bytes + 1);
                if (payload[0] != 'V' || payload[1] < 32 ||
                    payload[luma + 1] != (camera ? 210 : 80) ||
                    payload[luma + 2] != (camera ? 80 : 210))
                    fail("nv12");
            }
            close(clients[0]);
            expect(fds[0], 'D');
            printf("fixture_mode_check=passed|cam=%d|requested=%ux%u|native=%ux%u|bytes=%zu\n",
                camera, marble_modes[mode].width, marble_modes[mode].height,
                expected.width, expected.height, bytes);
        }
    }
    close(fds[0]);
    int status;
    return waitpid(pid, &status, 0) != pid || status != 0;
}
