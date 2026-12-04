#define _POSIX_C_SOURCE 200809L
#include <errno.h>
#include <fcntl.h>
#include <linux/input.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <time.h>
#include <unistd.h>

static int send_key(int fd, int pressed)
{
    const struct input_event events[] = {
        { .type = EV_KEY, .code = KEY_POWER, .value = pressed },
        { .type = EV_SYN, .code = SYN_REPORT },
    };
    return write(fd, events, sizeof(events)) == (ssize_t)sizeof(events) ? 0 : -1;
}

int main(int argc, char **argv)
{
    if (argc != 2)
        return 2;
    int fd = open(argv[1], O_RDWR | O_CLOEXEC);
    if (fd < 0) {
        perror(argv[1]);
        return 1;
    }

    char name[64] = {0};
    unsigned char keys[KEY_MAX / 8 + 1] = {0};
    int status = 1;
    if (ioctl(fd, EVIOCGNAME(sizeof(name)), name) < 0 ||
        strcmp(name, "pmic_pwrkey") != 0 ||
        ioctl(fd, EVIOCGBIT(EV_KEY, sizeof(keys)), keys) < 0 ||
        !(keys[KEY_POWER / 8] & (1U << (KEY_POWER % 8)))) {
        fputs("Expected the Redmi PMIC KEY_POWER input device\n", stderr);
        goto done;
    }

    if (send_key(fd, 1) < 0) {
        perror("Send KEY_POWER press");
        goto done;
    }
    struct timespec delay = { .tv_nsec = 120000000 };
    while (nanosleep(&delay, &delay) < 0 && errno == EINTR)
        ;
    if (send_key(fd, 0) < 0) {
        perror("Send KEY_POWER release");
        goto done;
    }
    printf("marble_powerkey=sent|device=%s|source=%s|path=evdev-injection\n", argv[1], name);
    status = 0;
done:
    close(fd);
    return status;
}
