#include <errno.h>
#include <stdio.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>

int main(void)
{
    const struct sockaddr_un path = {
        .sun_family = AF_UNIX, .sun_path = "/usr/share/jolla-camera/marble.sock"
    };
    int fd = socket(AF_UNIX, SOCK_STREAM, 0);
    if (fd < 0)
        return 2;
    if (connect(fd, (const struct sockaddr *)&path, sizeof(path)) < 0) {
        int denied = errno == EACCES;
        perror("camera socket connect");
        close(fd);
        return denied ? 13 : 2;
    }
    close(fd);
    puts("camera socket connect succeeded");
    return 0;
}
