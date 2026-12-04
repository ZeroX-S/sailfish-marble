#include <fcntl.h>
#include <linux/android/binderfs.h>
#include <stdio.h>
#include <sys/ioctl.h>
#include <unistd.h>

int main(int argc, char **argv)
{
    if (argc != 2)
        return 2;

    int fd = open(argv[1], O_RDONLY | O_CLOEXEC | O_NOFOLLOW);
    if (fd < 0) {
        perror("open binder-control");
        return 1;
    }

    struct binderfs_device device = {.name = "marble-hwbinder"};
    int result = ioctl(fd, BINDER_CTL_ADD, &device);
    if (result < 0)
        perror("create hwbinder");
    close(fd);
    return result < 0;
}
