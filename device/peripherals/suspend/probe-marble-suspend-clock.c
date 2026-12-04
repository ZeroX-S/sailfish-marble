#define _POSIX_C_SOURCE 200809L
#include <stdint.h>
#include <stdio.h>
#include <time.h>

static int64_t milliseconds(const struct timespec *value)
{
    return value->tv_sec * INT64_C(1000) + value->tv_nsec / 1000000;
}

int main(void)
{
    struct timespec monotonic;
    struct timespec boottime;

    if (clock_gettime(CLOCK_MONOTONIC, &monotonic) != 0 ||
        clock_gettime(CLOCK_BOOTTIME, &boottime) != 0) {
        perror("clock_gettime");
        return 1;
    }
    printf("%lld\n", (long long)(milliseconds(&boottime) - milliseconds(&monotonic)));
    return 0;
}
