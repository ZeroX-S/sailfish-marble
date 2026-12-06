#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <signal.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/signalfd.h>
#include <sys/socket.h>
#include <sys/wait.h>
#include <unistd.h>
#include "camera-led.h"

enum { LISTENER = 3 };

static bool finished(pid_t pid)
{
    int status;
    while (waitpid(pid, &status, 0) < 0) {
        if (errno != EINTR) return false;
    }
    return WIFEXITED(status) && WEXITSTATUS(status) == 0;
}

static bool authorize(const char *checker, int client)
{
    pid_t pid = fork();
    if (pid == 0) {
        if (dup2(client, STDIN_FILENO) < 0) _exit(126);
        execl(checker, checker, (char *)NULL);
        _exit(127);
    }
    return pid > 0 && finished(pid);
}

static int start_worker(const char *worker, pid_t *pid)
{
    int pair[2];
    if (socketpair(AF_UNIX, SOCK_SEQPACKET | SOCK_CLOEXEC, 0, pair)) return -1;
    *pid = fork();
    if (*pid == 0) {
        if (dup2(pair[1], LISTENER) < 0) _exit(126);
        close(pair[0]);
        close(pair[1]);
        sigset_t empty;
        sigemptyset(&empty);
        sigprocmask(SIG_SETMASK, &empty, NULL);
        execl(worker, worker, (char *)NULL);
        _exit(127);
    }
    close(pair[1]);
    if (*pid > 0) return pair[0];
    close(pair[0]);
    return -1;
}

static bool handoff(int worker, int client)
{
    char tag = 'C';
    struct iovec body = {.iov_base = &tag, .iov_len = 1};
    union {
        struct cmsghdr align;
        char bytes[CMSG_SPACE(sizeof(client))];
    } ancillary = {0};
    struct msghdr msg = {
        .msg_iov = &body, .msg_iovlen = 1,
        .msg_control = ancillary.bytes, .msg_controllen = sizeof(ancillary.bytes),
    };
    struct cmsghdr *cmsg = CMSG_FIRSTHDR(&msg);
    cmsg->cmsg_len = CMSG_LEN(sizeof(client));
    cmsg->cmsg_level = SOL_SOCKET;
    cmsg->cmsg_type = SCM_RIGHTS;
    *(int *)CMSG_DATA(cmsg) = client;
    return sendmsg(worker, &msg, MSG_NOSIGNAL) == 1;
}

static void stop_worker(int worker, pid_t pid)
{
    close(worker);
    fprintf(stderr, "marble_camera_worker=%s\n", finished(pid) ? "retired" : "failed");
}

int main(int argc, char **argv)
{
    const char *listen_pid = getenv("LISTEN_PID"), *listen_fds = getenv("LISTEN_FDS");
    int listening = 0;
    socklen_t len = sizeof(listening);
    if (argc != 3 || !listen_pid || atoi(listen_pid) != getpid() ||
        !listen_fds || atoi(listen_fds) != 1 ||
        getsockopt(LISTENER, SOL_SOCKET, SO_ACCEPTCONN, &listening, &len) || !listening ||
        fcntl(LISTENER, F_SETFD, FD_CLOEXEC) < 0) return 2;

    sigset_t terminate;
    sigemptyset(&terminate);
    sigaddset(&terminate, SIGTERM);
    sigaddset(&terminate, SIGINT);
    if (sigprocmask(SIG_BLOCK, &terminate, NULL)) return 2;
    int signals = signalfd(-1, &terminate, SFD_CLOEXEC);
    if (signals < 0) return 2;

    pid_t pid;
    int worker = start_worker(argv[2], &pid);
    if (worker < 0) return 1;
    bool ready = false, busy = false;
    int peer = -1;
    struct camera_led led = {.root = getenv("MARBLE_CAMERA_LED_ROOT")};
    if (!led.root) led.root = "/sys/class/leds";
    int result = 0;
    for (;;) {
        struct pollfd fds[] = {
            {.fd = signals, .events = POLLIN},
            {.fd = busy ? -1 : LISTENER, .events = POLLIN},
            {.fd = worker, .events = POLLIN},
            {.fd = peer, .events = POLLRDHUP},
        };
        int timeout = -1;
        if (led.mode) {
            int64_t expires = led.next;
            if (led.mode == 'T') expires += TORCH_MS - TORCH_REFRESH_MS;
            int64_t remaining = expires - monotonic_ms();
            timeout = remaining > 0 ? (int)remaining : 0;
        }
        int rc = poll(fds, peer >= 0 ? 4 : 3, timeout);
        if (rc < 0 && errno == EINTR) continue;
        if (fds[0].revents) break;
        if (rc < 0 || (fds[1].revents & (POLLERR | POLLHUP | POLLNVAL))) {
            result = 1;
            break;
        }
        if (!rc && led.mode) led_off(&led);
        if (fds[3].revents) {
            led_off(&led);
            close(peer);
            peer = -1;
        }
        if (fds[2].revents) {
            char state;
            if (recv(worker, &state, 1, 0) != 1) {
                result = 1;
                break;
            }
            if (state == 'R' && !ready) {
                ready = true;
                fprintf(stderr, "marble_camera_worker=prewarmed\n");
            } else if (state == 'D' && ready && busy) {
                led_off(&led);
                if (peer >= 0) close(peer);
                peer = -1;
                busy = false;
            } else if (ready && busy && (state == 'F' || state == 'T' || state == 'O')) {
                if (peer >= 0) led_on(&led, state);
                if (state == 'F' && send(worker, "A", 1, MSG_NOSIGNAL) != 1) {
                    result = 1;
                    break;
                }
            } else {
                result = 1;
                break;
            }
        }
        if (!(fds[1].revents & POLLIN)) continue;
        int client = accept4(LISTENER, NULL, NULL, SOCK_CLOEXEC | SOCK_NONBLOCK);
        if (client < 0) {
            if (errno == EINTR || errno == EAGAIN || errno == ECONNABORTED)
                continue;
            perror("marble_camera_accept");
            result = 1;
            break;
        }
        if (authorize(argv[1], client)) {
            /* The control queue also handles an early launch during pre-warm. */
            busy = handoff(worker, client);
            if (busy) peer = client;
            else result = 1;
        }
        if (peer != client) close(client);
        if (result) break;
    }
    led_off(&led);
    if (peer >= 0) close(peer);
    stop_worker(worker, pid);
    close(signals);
    return result;
}
