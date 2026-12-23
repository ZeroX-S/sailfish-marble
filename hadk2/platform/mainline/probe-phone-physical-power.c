#include <errno.h>
#include <fcntl.h>
#include <linux/input.h>
#include <poll.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <time.h>
#include <unistd.h>

static int display_state(const char *path)
{
    char value[32] = {0};
    int fd = open(path, O_RDONLY | O_CLOEXEC);
    if (fd < 0)
        return -1;
    ssize_t bytes = read(fd, value, sizeof(value) - 1);
    close(fd);
    if (bytes < 2)
        return -1;
    if (!strncmp(value, "On", 2))
        return 1;
    if (!strncmp(value, "Off", 3))
        return 0;
    return -1;
}

static int64_t boot_us(void)
{
    struct timespec now;
    if (clock_gettime(CLOCK_BOOTTIME, &now) != 0)
        return -1;
    return (int64_t)now.tv_sec * 1000000 + now.tv_nsec / 1000;
}

int main(int argc, char **argv)
{
    if (argc != 3)
        return 2;
    int event_fd = open(argv[1], O_RDONLY | O_NONBLOCK | O_CLOEXEC);
    int clock_id = CLOCK_BOOTTIME;
    if (event_fd < 0 || ioctl(event_fd, EVIOCSCLOCKID, &clock_id) != 0) {
        perror("power input/open clock");
        return 1;
    }
    int last = display_state(argv[2]);
    int64_t start = boot_us();
    if (last != 1 || start < 0) {
        fprintf(stderr, "power display setup requires DPMS On\n");
        return 1;
    }
    setvbuf(stdout, NULL, _IOLBF, 0);
    printf("marble_power_key=armed|clock=boottime|display=On|seconds=300\n");
    int64_t last_press = -1;
    unsigned presses = 0;
    unsigned first_correlated_press = 0;
    int first_correlated_state = -1;
    struct pollfd input = {.fd = event_fd, .events = POLLIN};
    while (boot_us() - start < 300000000) {
        int ready = poll(&input, 1, 180);
        if (ready < 0 && errno != EINTR)
            return 1;
        if (input.revents & (POLLERR | POLLHUP | POLLNVAL))
            return 1;
        if (ready > 0 && (input.revents & POLLIN)) {
            struct input_event event;
            while (read(event_fd, &event, sizeof(event)) == sizeof(event)) {
                if (event.type != EV_KEY || event.code != KEY_POWER)
                    continue;
                if (event.value == 0) {
                    int64_t release = (int64_t)event.time.tv_sec * 1000000 + event.time.tv_usec;
                    printf("marble_power_key_release|uptime_us=%lld\n", (long long)release);
                }
                if (event.value != 1)
                    continue;
                presses++;
                last_press = (int64_t)event.time.tv_sec * 1000000 + event.time.tv_usec;
                printf("marble_power_key_press|index=%u|uptime_us=%lld\n", presses, (long long)last_press);
            }
        }
        int current = display_state(argv[2]);
        if (current < 0 || current == last)
            continue;
        int64_t delta = boot_us() - last_press;
        int near_press = last_press >= 0 && delta >= 0 && delta <= 3000000;
        printf("marble_power_key_display|from=%s|to=%s|press_index=%u|correlated=%s\n",
               last ? "On" : "Off", current ? "On" : "Off", presses, near_press ? "yes" : "no");
        if (near_press) {
            if (first_correlated_press && presses > first_correlated_press &&
                current != first_correlated_state) {
                const char *sequence = current ? "on-off-on" : "off-on-off";
                printf("marble_power_key=ready|scope=physical-pmic-two-press|dpms=%s\n", sequence);
                close(event_fd);
                return 0;
            }
            first_correlated_press = presses;
            first_correlated_state = current;
        }
        last = current;
    }
    printf("marble_power_key=incomplete|presses=%u|first_correlated_press=%u\n", presses, first_correlated_press);
    close(event_fd);
    return 3;
}
