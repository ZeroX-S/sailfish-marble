#define _GNU_SOURCE

#include <errno.h>
#include <fcntl.h>
#include <linux/input.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <time.h>
#include <unistd.h>

static int parse_value(const char *text, long min, long max, long *value)
{
    char *end;
    errno = 0;
    long parsed = strtol(text, &end, 10);
    if (errno || end == text || *end || parsed < min || parsed > max)
        return -1;
    *value = parsed;
    return 0;
}

static int write_event(int fd, const struct input_event *event)
{
    ssize_t count;
    do {
        count = write(fd, event, sizeof *event);
    } while (count < 0 && errno == EINTR);
    if (count == sizeof *event)
        return 0;
    if (count >= 0)
        errno = EIO;
    return -1;
}

int main(int argc, char **argv)
{
    long duration_ms = 120, level = 18000;
    if (argc < 2 || argc > 4 ||
        (argc > 2 && parse_value(argv[2], 1, 65535, &duration_ms)) ||
        (argc > 3 && parse_value(argv[3], 0, 32767, &level))) {
        fprintf(stderr, "usage: %s <dev> [duration_ms (1-65535)] [level_0_32767]\n", argv[0]);
        return 2;
    }

    int fd = open(argv[1], O_RDWR | O_CLOEXEC | O_NOFOLLOW);
    if (fd < 0) {
        perror("open haptics event device");
        return 1;
    }

    char name[128] = {0};
    if (ioctl(fd, EVIOCGNAME(sizeof(name) - 1), name) < 0 ||
        strcmp(name, "qcom-hv-haptics") != 0) {
        fprintf(stderr, "expected qcom-hv-haptics, found '%s'\n", name);
        close(fd);
        return 1;
    }

    struct ff_effect effect = {
        .type = FF_CONSTANT,
        .id = -1,
        .replay.length = duration_ms,
        .u.constant.level = level,
    };
    if (ioctl(fd, EVIOCSFF, &effect) < 0) {
        perror("upload haptic effect");
        close(fd);
        return 1;
    }

    struct input_event event = {.type = EV_FF, .code = effect.id, .value = 1};
    int result = 1;
    if (write_event(fd, &event) == 0) {
        const long wait_ms = duration_ms + 60;
        struct timespec duration = {
            .tv_sec = wait_ms / 1000,
            .tv_nsec = wait_ms % 1000 * 1000000,
        };
        int sleep_status;
        do {
            sleep_status = nanosleep(&duration, &duration);
        } while (sleep_status < 0 && errno == EINTR);
        if (sleep_status < 0)
            perror("wait for haptic effect");
        event.value = 0;
        if (write_event(fd, &event) == 0)
            result = sleep_status < 0;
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
        printf("marble_native_haptics=ready|device=qcom-hv-haptics|effect=constant|duration_ms=%ld|level=%ld\n",
               duration_ms, level);
    return result;
}
