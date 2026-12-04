#define _POSIX_C_SOURCE 200809L
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <stdio.h>
#include <sys/wait.h>
#include <unistd.h>

#define STATE "/sys/class/touch/touch_dev/gesture_double_tap_state"
#define BRIDGE "/usr/local/libexec/marble-dt2w-bridge"

static int dispatch(void)
{
    pid_t pid = fork();
    if (pid < 0)
        return -1;
    if (pid == 0) {
        execl(BRIDGE, BRIDGE, "--pending", (char *)NULL);
        perror(BRIDGE);
        _exit(127);
    }
    int status;
    while (waitpid(pid, &status, 0) < 0)
        if (errno != EINTR)
            return -1;
    if (!WIFEXITED(status) || WEXITSTATUS(status) != 0)
        fprintf(stderr, "DT2W policy helper failed (wait status %d)\n", status);
    return 0;
}

int main(void)
{
    struct pollfd p = { .fd = open(STATE, O_RDONLY | O_CLOEXEC),
                        .events = POLLPRI | POLLERR };
    if (p.fd < 0) {
        perror(STATE);
        return 1;
    }
    for (;;) {
        char buf[16];
        ssize_t n;
        if (lseek(p.fd, 0, SEEK_SET) < 0)
            break;
        do {
            n = read(p.fd, buf, sizeof buf);
        } while (n < 0 && errno == EINTR);
        if (n < 0)
            break;
        if (n != 2 || buf[1] != '\n' || (buf[0] != '0' && buf[0] != '1')) {
            errno = EIO;
            break;
        }
        if (buf[0] == '1' && dispatch() < 0)
            break;
        int rc;
        do {
            rc = poll(&p, 1, -1);
        } while (rc < 0 && errno == EINTR);
        if (rc < 0)
            break;
        if (p.revents & (POLLHUP | POLLNVAL)) {
            errno = ENODEV;
            break;
        }
        /* POLLERR accompanies POLLPRI on a normal kernfs change. */
    }
    perror("DT2W event loop");
    close(p.fd);
    return 1;
}
