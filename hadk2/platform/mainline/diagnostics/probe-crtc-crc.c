#define _POSIX_C_SOURCE 200809L
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

static long long monotonic_ms(void)
{
    struct timespec now;
    if (clock_gettime(CLOCK_MONOTONIC, &now) < 0) {
        perror("clock_gettime");
        exit(1);
    }
    return now.tv_sec * 1000LL + now.tv_nsec / 1000000;
}

int main(int argc, char **argv)
{
    char *end = NULL;
    long duration = argc == 3 ? strtol(argv[2], &end, 10) : 0;
    if (!end || *end || duration < 1 || duration > 30000) {
        fprintf(stderr, "Usage: %s CRC_DATA_PATH DURATION_MS\n", argv[0]);
        return 2;
    }
    int fd = open(argv[1], O_RDONLY | O_NONBLOCK | O_CLOEXEC);
    if (fd < 0) {
        perror(argv[1]);
        return 1;
    }
    struct pollfd input = {.fd = fd, .events = POLLIN};
    char buffer[8192], line[256];
    size_t used = 0;
    int frames = 0;
    long long deadline = monotonic_ms() + duration;
    for (;;) {
        long long remaining = deadline - monotonic_ms();
        if (remaining <= 0)
            break;
        int ready = poll(&input, 1, (int)remaining);
        if (ready == 0)
            break;
        if (ready < 0 && errno == EINTR)
            continue;
        if (ready < 0 || !(input.revents & POLLIN)) {
            fprintf(stderr, "CRC input disconnected\n");
            return 1;
        }
        ssize_t size = read(fd, buffer, sizeof(buffer));
        if (size < 0 && (errno == EINTR || errno == EAGAIN))
            continue;
        if (size <= 0) {
            perror("read CRC data");
            return 1;
        }
        long long sample_ms = monotonic_ms();
        for (ssize_t i = 0; i < size; ++i) {
            if (!buffer[i])
                continue;
            if (buffer[i] == '\n') {
                line[used] = '\0';
                printf("%lld %s\n", sample_ms, line);
                used = 0;
                ++frames;
            } else if (used < sizeof(line) - 1) {
                line[used++] = buffer[i];
            } else {
                fprintf(stderr, "Unexpected CRC record length\n");
                return 1;
            }
        }
    }
    close(fd);
    return frames == 0;
}
