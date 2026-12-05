/* Synthetic accept failure on a guest-local listener. No camera or client. */
#define _GNU_SOURCE
#include <assert.h>
#include <sys/un.h>
#define main dispatch_main
#include "../device/peripherals/camera/viewfinder/dispatch-camera.c"
#undef main

static int accepts;
int __wrap_accept4(int fd, struct sockaddr *addr, socklen_t *len, int flags)
{
    (void)fd; (void)addr; (void)len; (void)flags;
    assert(++accepts <= 2);
    errno = accepts == 1 ? EINTR : EMFILE;
    return -1;
}

int __wrap_poll(struct pollfd *fds, nfds_t n, int timeout)
{
    (void)timeout;
    assert(n == 3);
    fds[1].revents = POLLIN;
    return 1;
}

int main(void)
{
    int fd = socket(AF_UNIX, SOCK_STREAM, 0);
    struct sockaddr_un addr = {.sun_family=AF_UNIX};
    assert(fd >= 0 && bind(fd, (struct sockaddr *)&addr, sizeof(sa_family_t)) == 0);
    assert(listen(fd, 1) == 0 && dup2(fd, LISTENER) == LISTENER);
    if (fd != LISTENER) close(fd);
    char pid[24];
    snprintf(pid, sizeof pid, "%d", getpid());
    setenv("LISTEN_PID", pid, 1);
    setenv("LISTEN_FDS", "1", 1);
    char *args[] = {"dispatch", "/bin/false", "/bin/true", NULL};
    assert(dispatch_main(3, args) == 1 && accepts == 2);
    assert(waitpid(-1, NULL, WNOHANG) == -1 && errno == ECHILD);
    puts("dispatch_interrupted_retry_fatal_accept_worker_reaped=passed");
    return 0;
}
