#define _GNU_SOURCE
#include <stdio.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>

int main(int argc, char **argv)
{
    struct sockaddr_un address = {.sun_family = AF_UNIX};
    if (argc != 2 || strlen(argv[1]) >= sizeof(address.sun_path))
        return 2;

    int fd = socket(AF_UNIX, SOCK_DGRAM | SOCK_CLOEXEC, 0);
    if (fd < 0) {
        perror("socket logdw");
        return 1;
    }

    strcpy(address.sun_path, argv[1]);
    if (bind(fd, (const struct sockaddr *)&address, sizeof(address)) < 0) {
        perror("bind logdw");
        close(fd);
        return 1;
    }

    setvbuf(stdout, NULL, _IOLBF, 0);
    char buffer[4096];
    ssize_t count;
    while ((count = recv(fd, buffer, sizeof(buffer), 0)) > 13) {
        const char *tag = buffer + 12;
        const char *message = memchr(tag, 0, (size_t)(count - 12));
        if (message && ++message < buffer + count)
            printf("%s: %.*s\n", tag, (int)(buffer + count - message), message);
    }
    close(fd);
    return 0;
}
