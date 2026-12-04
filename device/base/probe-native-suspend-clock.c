#define _POSIX_C_SOURCE 200809L
#include <stdint.h>
#include <stdio.h>
#include <time.h>
static int64_t ms(const struct timespec *clock)
{
    return clock->tv_sec * INT64_C(1000) + clock->tv_nsec / 1000000;
}
int main(void)
{
    struct timespec monotonic, boottime;
    if (clock_gettime(CLOCK_MONOTONIC, &monotonic) ||
        clock_gettime(CLOCK_BOOTTIME, &boottime)) {
        perror("clock_gettime");
        return 1;
    }
    printf("%lld\n", (long long)(ms(&boottime) - ms(&monotonic)));
    return 0;
}
