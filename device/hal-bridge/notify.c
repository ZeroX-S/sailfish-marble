#include <errno.h>
#include <stddef.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>

int marble_notify_ready(void)
{
    const char *path = getenv("NOTIFY_SOCKET");
    if (!path)
        return 0;

    struct sockaddr_un address = {.sun_family = AF_UNIX};
    size_t length = strlen(path);
    if ((path[0] != '/' && path[0] != '@') || length >= sizeof(address.sun_path)) {
        errno = EINVAL;
        return -1;
    }
    memcpy(address.sun_path, path, length + 1);
    if (path[0] == '@')
        address.sun_path[0] = '\0';
    else
        ++length;

    int fd = socket(AF_UNIX, SOCK_DGRAM | SOCK_CLOEXEC, 0);
    if (fd < 0)
        return -1;
    const char message[] = "READY=1";
    ssize_t sent = sendto(fd, message, sizeof(message) - 1, MSG_NOSIGNAL,
        (struct sockaddr *)&address, offsetof(struct sockaddr_un, sun_path) + length);
    int saved = errno;
    close(fd);
    errno = saved;
    return sent < 0 ? -1 : 0;
}
