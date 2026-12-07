#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <signal.h>
#include <stdbool.h>
#include <stdio.h>
#include <string.h>
#include <sys/file.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <sys/wait.h>
#include <unistd.h>

#define SOCKET_DIR "/run/marble-geoclue"
#define PROVIDER "marble-geoclue@100000.service"
#define SAILFISH_UID 100000

static const struct sockaddr_un bridge_address = {
    .sun_family = AF_UNIX,
    .sun_path = SOCKET_DIR "/bridge.sock",
};

static void stop_client(int signal_number)
{
    (void)signal_number;
    /* The user manager can stop a Type=dbus unit as soon as the name drops. */
    _exit(0);
}

static int client(void)
{
    if (signal(SIGTERM, stop_client) == SIG_ERR) {
        perror("GeoClue bridge SIGTERM handler");
        return 1;
    }
    int fd = socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
    if (fd < 0 || connect(fd, (const struct sockaddr *)&bridge_address,
                         sizeof(bridge_address)) < 0) {
        perror("GeoClue bridge connection");
        return 1;
    }

    /* This socket is the lease. Stopping the user unit closes it. */
    unsigned char result;
    ssize_t count;
    do {
        count = read(fd, &result, sizeof(result));
    } while (count < 0 && errno == EINTR);
    close(fd);
    return count == sizeof(result) && result == 0 ? 0 : 1;
}

static pid_t systemctl(bool start)
{
    pid_t pid = fork();
    if (pid == 0) {
        close(STDIN_FILENO);
        if (start)
            execl("/usr/bin/systemctl", "systemctl", "--wait", "start", PROVIDER, (char *)NULL);
        else
            execl("/usr/bin/systemctl", "systemctl", "stop", PROVIDER, (char *)NULL);
        perror("GeoClue bridge systemctl");
        _exit(1);
    }
    return pid;
}

static int disconnected(int timeout_ms)
{
    struct pollfd peer = {.fd = STDIN_FILENO, .events = POLLRDHUP};
    int ready;
    do {
        ready = poll(&peer, 1, timeout_ms);
    } while (ready < 0 && errno == EINTR);
    return ready != 0;
}

static int serve(void)
{
    struct ucred peer;
    socklen_t length = sizeof(peer);
    if (getsockopt(STDIN_FILENO, SOL_SOCKET, SO_PEERCRED, &peer, &length) < 0 ||
        length != sizeof(peer) || peer.uid != SAILFISH_UID) {
        fputs("GeoClue bridge rejected a connection outside the Sailfish session\n", stderr);
        return 0;
    }

    /* The user manager coalesces D-Bus requests. Serialize replacement leases
     * while a preceding activation is still finishing or being stopped. */
    int lock = open(SOCKET_DIR "/lease.lock", O_CREAT | O_CLOEXEC | O_NOFOLLOW | O_RDWR, 0600);
    if (lock < 0 || flock(lock, LOCK_EX) < 0) {
        perror("GeoClue bridge lease");
        return 1;
    }
    if (disconnected(0))
        return 0;

    pid_t worker = systemctl(true);
    if (worker < 0) {
        perror("GeoClue bridge start");
        return 1;
    }
    int status;
    for (;;) {
        pid_t finished = waitpid(worker, &status, WNOHANG);
        if (finished == worker) {
            unsigned char result = !(WIFEXITED(status) && WEXITSTATUS(status) == 0);
            (void)send(STDIN_FILENO, &result, sizeof(result), MSG_NOSIGNAL);
            return result;
        }
        if (finished < 0 && errno != EINTR) {
            perror("GeoClue bridge wait");
            return 1;
        }
        if (disconnected(200))
            break;
    }

    /* Reap the start client before issuing StopUnit, with the lease still held. */
    (void)kill(worker, SIGTERM);
    while (waitpid(worker, NULL, 0) < 0 && errno == EINTR)
        ;
    worker = systemctl(false);
    if (worker < 0) {
        perror("GeoClue bridge stop");
        return 1;
    }
    pid_t finished;
    do {
        finished = waitpid(worker, &status, 0);
    } while (finished < 0 && errno == EINTR);
    return finished != worker || !WIFEXITED(status) || WEXITSTATUS(status) != 0;
}

int main(int argc, char *argv[])
{
    if (argc == 1)
        return client();
    if (argc == 2 && strcmp(argv[1], "--serve") == 0)
        return serve();
    return 2;
}
