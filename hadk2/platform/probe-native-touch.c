#include <errno.h>
#include <fcntl.h>
#include <linux/input.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <unistd.h>

static int parse_position(const char *argument, int *position)
{
    char *end;
    errno = 0;
    long value = strtol(argument, &end, 10);
    if (errno || end == argument || *end || value < 0 || value > 1000)
        return -1;
    *position = (int)value;
    return 0;
}

static int convert_axis(int fd, int axis, int fraction, int *position, int *alternate)
{
    struct input_absinfo limits;
    if (ioctl(fd, EVIOCGABS(axis), &limits) < 0 || limits.maximum <= limits.minimum)
        return -1;
    *position = (int)(limits.minimum +
                      ((long)limits.maximum - limits.minimum) * fraction / 1000);
    if (alternate) {
        long middle = limits.minimum + ((long)limits.maximum - limits.minimum) / 2;
        *alternate = *position <= middle ? limits.maximum : limits.minimum;
    }
    return 0;
}

int main(int argc, char **argv)
{
    int x, y;
    int end_x = 0, end_y = 0;
    int swipe = argc == 6;
    if ((argc != 4 && !swipe) || parse_position(argv[2], &x) < 0 ||
        parse_position(argv[3], &y) < 0 ||
        (swipe && (parse_position(argv[4], &end_x) < 0 || parse_position(argv[5], &end_y) < 0))) {
        fprintf(stderr, "usage: %s DEVICE X Y [END_X END_Y] (per thousand)\n", argv[0]);
        return 2;
    }
    int fd = open(argv[1], O_RDWR | O_CLOEXEC);
    if (fd < 0) {
        perror(argv[1]);
        return 1;
    }
    char name[128] = {0};
    if (ioctl(fd, EVIOCGNAME(sizeof(name) - 1), name) <= 0 ||
        (strcmp(name, "goodix_ts") != 0 &&
         strcmp(name, "Goodix Berlin Capacitive TouchScreen") != 0)) {
        fprintf(stderr, "refusing input on an unexpected evdev device\n");
        close(fd);
        return 1;
    }
    int alternate_x, alternate_y;
    if (convert_axis(fd, ABS_MT_POSITION_X, x, &x, &alternate_x) < 0 ||
        convert_axis(fd, ABS_MT_POSITION_Y, y, &y, &alternate_y) < 0 ||
        (swipe && (convert_axis(fd, ABS_MT_POSITION_X, end_x, &end_x, NULL) < 0 ||
                   convert_axis(fd, ABS_MT_POSITION_Y, end_y, &end_y, NULL) < 0))) {
        fprintf(stderr, "unable to read multitouch axis ranges\n");
        close(fd);
        return 1;
    }
    struct input_event down[] = {
        {.type = EV_ABS, .code = ABS_MT_SLOT, .value = 0},
        {.type = EV_ABS, .code = ABS_MT_TRACKING_ID, .value = 8200},
        // evdev remembers slot coordinates after release. Force both axes
        // into this report so a newly opened reader receives the full contact.
        {.type = EV_ABS, .code = ABS_MT_POSITION_X, .value = alternate_x},
        {.type = EV_ABS, .code = ABS_MT_POSITION_Y, .value = alternate_y},
        {.type = EV_ABS, .code = ABS_MT_POSITION_X, .value = x},
        {.type = EV_ABS, .code = ABS_MT_POSITION_Y, .value = y},
        {.type = EV_KEY, .code = BTN_TOUCH, .value = 1},
        {.type = EV_SYN, .code = SYN_REPORT, .value = 0},
    };
    struct input_event up[] = {
        {.type = EV_ABS, .code = ABS_MT_SLOT, .value = 0},
        {.type = EV_ABS, .code = ABS_MT_TRACKING_ID, .value = -1},
        {.type = EV_KEY, .code = BTN_TOUCH, .value = 0},
        {.type = EV_SYN, .code = SYN_REPORT, .value = 0},
    };
    ssize_t down_bytes = write(fd, down, sizeof(down));
    int move_ok = 1;
    if (swipe && down_bytes == sizeof(down)) {
        const int steps = 24;
        for (int step = 1; step <= steps; step++) {
            usleep(18000);
            struct input_event move[] = {
                {.type = EV_ABS, .code = ABS_MT_SLOT, .value = 0},
                {.type = EV_ABS, .code = ABS_MT_POSITION_X, .value = x + (end_x - x) * step / steps},
                {.type = EV_ABS, .code = ABS_MT_POSITION_Y, .value = y + (end_y - y) * step / steps},
                {.type = EV_SYN, .code = SYN_REPORT, .value = 0},
            };
            if (write(fd, move, sizeof(move)) != sizeof(move)) {
                move_ok = 0;
                break;
            }
        }
    } else if (!swipe) {
        usleep(120000);
    }
    ssize_t up_bytes = write(fd, up, sizeof(up));
    close(fd);
    if (down_bytes != sizeof(down) || !move_ok || up_bytes != sizeof(up)) {
        fprintf(stderr, "failed to deliver touch sequence\n");
        return 1;
    }
    printf("marble_evdev_injection=sent|device=%s|driver=%s|x=%d|y=%d", argv[1], name, x, y);
    if (swipe) printf("|end_x=%d|end_y=%d", end_x, end_y);
    putchar('\n');
    return 0;
}
