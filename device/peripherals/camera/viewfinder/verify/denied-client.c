#include <errno.h>
#include <poll.h>
#include <stdio.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>

int main(void)
{
    const struct sockaddr_un addr = {.sun_family = AF_UNIX, .sun_path = "/usr/share/jolla-camera/marble.sock"};
    int fd = socket(AF_UNIX, SOCK_STREAM, 0);
    if (fd < 0 || connect(fd, (const struct sockaddr *)&addr, sizeof(addr))) return 1;
    if (send(fd, "0", 1, MSG_NOSIGNAL) != 1 && errno != EPIPE) return 1;
    struct pollfd ready = {.fd = fd, .events = POLLIN};
    if (poll(&ready, 1, 8000) != 1) return 1;
    char byte;
    ssize_t n = recv(fd, &byte, 1, 0);
    if (n != 0 && !(n < 0 && errno == ECONNRESET)) return 1;
    puts("unauthorized_client=connected-and-closed-without-frame");
    return 0;
}
