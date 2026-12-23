#define _POSIX_C_SOURCE 200809L
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <sys/ioctl.h>
#include <time.h>
#include <unistd.h>

#define DSPS_IOCTL_READ_SLOW_TIMER _IOR('d', 3, unsigned int *)

int main(int argc, char **argv)
{
    if (argc != 2) return 2;
    int fd = open(argv[1], O_RDONLY | O_NOFOLLOW | O_CLOEXEC);
    if (fd < 0) {
        perror("open SSC timer");
        return 1;
    }

    uint32_t start, stop;
    struct timespec sleep_time = {.tv_nsec = 100000000};
    int failed = ioctl(fd, DSPS_IOCTL_READ_SLOW_TIMER, &start) < 0 ||
        nanosleep(&sleep_time, NULL) < 0 || ioctl(fd, DSPS_IOCTL_READ_SLOW_TIMER, &stop) < 0;
    close(fd);
    if (failed) {
        perror("read SSC timer");
        return 1;
    }

    uint32_t dt = stop - start;
    if (dt < 3000 || dt > 32768) {
        fprintf(stderr, "unexpected SSC timer delta: %u\n", dt);
        return 1;
    }
    printf("marble_ssc_timer=ready|delta=%u|nominal_hz=32768\n", dt);
    return 0;
}
