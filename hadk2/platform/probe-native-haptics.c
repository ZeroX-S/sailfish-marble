#define _GNU_SOURCE

#include <errno.h>
#include <fcntl.h>
#include <linux/input.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <time.h>
#include <unistd.h>

int main(int argc, char **argv)
{
    if (argc != 2) {
        fprintf(stderr, "usage: %s /dev/input/eventN\n", argv[0]);
        return 2;
    }

    int fd = open(argv[1], O_RDWR | O_CLOEXEC | O_NOFOLLOW);
    if (fd < 0) {
        perror("open haptics event device");
        return 1;
    }

    char name[128] = {0};
    if (ioctl(fd, EVIOCGNAME(sizeof(name) - 1), name) < 0 ||
        (strcmp(name, "qcom-hv-haptics") != 0 && strcmp(name, "spmi_haptics") != 0)) {
        fprintf(stderr, "unexpected Qualcomm haptics device '%s'\n", name);
        close(fd);
        return 1;
    }

    struct ff_effect effect = {
        .type = FF_CONSTANT,
        .id = -1,
        .replay.length = 120,
        .u.constant.level = 0x1800,
    };
    if (ioctl(fd, EVIOCSFF, &effect) < 0) {
        perror("upload haptic effect");
        close(fd);
        return 1;
    }

    struct input_event event = {.type = EV_FF, .code = effect.id, .value = 1};
    int result = 1;
    if (write(fd, &event, sizeof(event)) == sizeof(event)) {
        struct timespec duration = {.tv_nsec = 180000000};
        while (nanosleep(&duration, &duration) < 0 && errno == EINTR) {
        }
        event.value = 0;
        if (write(fd, &event, sizeof(event)) == sizeof(event))
            result = 0;
        else
            perror("stop haptic effect");
    } else {
        perror("play haptic effect");
    }
    if (ioctl(fd, EVIOCRMFF, effect.id) < 0) {
        perror("erase haptic effect");
        result = 1;
    }
    close(fd);
    if (result == 0)
        printf("marble_native_haptics=ready|device=%s|effect=constant|duration_ms=120|level=6144\n", name);
    return result;
}
