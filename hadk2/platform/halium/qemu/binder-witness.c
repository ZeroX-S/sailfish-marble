#include <fcntl.h>
#include <linux/android/binder.h>
#include <stdio.h>
#include <sys/ioctl.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>

int main(void)
{
    static const char *const binder_paths[] = {
        "/dev/binder",
        "/dev/hwbinder",
        "/dev/vndbinder",
    };
    static const struct sockaddr_un property_address = {
        .sun_family = AF_UNIX,
        .sun_path = "/dev/socket/property_service",
    };
    size_t index;
    FILE *witness;
    int socket_fd;

    if (getpid() != 1)
        return 1;

    for (index = 0; index < sizeof(binder_paths) / sizeof(binder_paths[0]); index++) {
        struct binder_version version;
        int fd = open(binder_paths[index], O_RDWR | O_CLOEXEC);

        if (fd == -1)
            return 2;
        if (ioctl(fd, BINDER_VERSION, &version) == -1 ||
                version.protocol_version != BINDER_CURRENT_PROTOCOL_VERSION)
            return 3;
        close(fd);
    }

    witness = fopen("/dev/socket/marble_halium_binder_probe", "w");
    if (!witness)
        return 4;
    fputs("marble_halium_binder=ready|devices=3|pid=1\n", witness);
    if (fclose(witness) != 0)
        return 5;

    socket_fd = socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
    if (socket_fd == -1 || bind(socket_fd, (const struct sockaddr *)&property_address,
                sizeof(property_address)) == -1 || listen(socket_fd, 1) == -1)
        return 6;

    for (;;)
        pause();
}
