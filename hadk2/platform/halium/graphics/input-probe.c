#define _POSIX_C_SOURCE 200809L
#include <fcntl.h>
#include <linux/input.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <unistd.h>

int main(int argc, char **argv)
{
    const char *device = "/dev/input/marble-touch";
    if (argc != 1) {
        fprintf(stderr, "Usage: %s\n", argv[0]);
        return 2;
    }
    struct input_absinfo x, y, slots;
    char name[128] = {0};
    int fd = open(device, O_RDONLY | O_CLOEXEC);
    if (fd < 0) {
        perror(device);
        return 1;
    }
    int valid = ioctl(fd, EVIOCGNAME(sizeof name - 1), name) > 0 &&
                !strcmp(name, "goodix_ts") && ioctl(fd, EVIOCGABS(ABS_MT_POSITION_X), &x) == 0 &&
                ioctl(fd, EVIOCGABS(ABS_MT_POSITION_Y), &y) == 0 &&
                ioctl(fd, EVIOCGABS(ABS_MT_SLOT), &slots) == 0 &&
                x.maximum > x.minimum && y.maximum > y.minimum && slots.maximum >= slots.minimum;
    close(fd);
    if (!valid) {
        fputs("marble_halium_touch=blocked|reason=not-the-v9-goodix-multitouch-device\n", stderr);
        return 1;
    }
    printf("marble_halium_touch=ready|driver=%s|x=%d..%d|y=%d..%d|slots=%d..%d\n",
           name, x.minimum, x.maximum, y.minimum, y.maximum, slots.minimum, slots.maximum);
    return 0;
}
