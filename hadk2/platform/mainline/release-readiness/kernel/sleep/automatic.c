// SPDX-License-Identifier: LGPL-2.1-only
// Invoke the real MCE backend only inside the bounded ARM virt guest.
#include "libwakelock.h"
#include <unistd.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

static char value[2048];
static const char *readval(const char *path)
{
    FILE *stream = fopen(path, "r");
    if (!stream) exit(41);
    size_t n = fread(value, 1, sizeof value - 1, stream);
    if (ferror(stream) || n == sizeof value - 1) exit(42);
    fclose(stream);
    value[n] = 0;
    value[strcspn(value, "\n")] = 0;
    return value;
}
static long long ms(clockid_t id)
{
    struct timespec ts;
    if (clock_gettime(id, &ts)) exit(43);
    return ts.tv_sec * 1000LL + ts.tv_nsec / 1000000;
}
#ifdef DELAY_CASE
# include <signal.h>
static int target;
#endif
int main(void)
{
    const char *counter = "/sys/power/suspend_stats/success";
    const char *mode = "/sys/power/autosleep";
    const char *guard = "virt_mce_guard";
    if (getuid() || strcmp(readval("/sys/firmware/devicetree/base/compatible"), "linux,dummy-virt") ||
        !strstr(readval("/proc/cmdline"), "marble_sleep_virt=1") ||
        strcmp(readval("/sys/block/vda/serial"), "marble-sleep-lab") ||
        strcmp(readval("/sys/block/vda/ro"), "1") || !access("/dev/kgsl-3d0", F_OK) ||
        strcmp(readval("/sys/devices/system/cpu/cpuidle/current_driver"), "marble_virt_wfi") ||
        strcmp(readval("/sys/class/rtc/rtc0/name"), "rtc-pl031 9010000.pl031") ||
        strcmp(readval("/sys/power/mem_sleep"), "[s2idle]") || strcmp(readval(mode), "off") ||
        strcmp(readval(counter), "0") || lwl_probe()!=SUSPEND_TYPE_AUTO) return 44;
    setbuf(stdout, NULL);
    wakelock_lock(guard, -1);
    if (!strstr(readval("/sys/power/wake_lock"), guard)) return 45;
    wakelock_allow_suspend();
    usleep(250000);
    if (strcmp(readval(mode), "freeze") || strcmp(readval(counter), "0")) return 46;
    puts("mce_model=auto|guard=held|autosleep=freeze|success=0");
    long long a=ms(CLOCK_MONOTONIC), t=ms(CLOCK_BOOTTIME);
#ifdef DELAY_CASE
    if(kill(target,SIGSTOP)!=0)return 51;
    printf("consumer=stopped|pid=%d\n",target);
    usleep(80000);
#endif
    wakelock_unlock(guard);
    while (!strcmp(readval(counter), "0") && ms(CLOCK_BOOTTIME)-t < 10500)
        usleep(10000);
#ifdef DELAY_CASE
    usleep(350000);
    FILE *stats=fopen("/sys/kernel/debug/wakeup_sources","r");
    if (!stats) return 55;
    char line[1024];
    while (fgets(line,sizeof line,stats)) {
        if (strstr(line,"timerfd") || strstr(line,"eventpoll"))
            printf("pending_ws=%s",line);
    }
    fclose(stats);
    if(kill(target,SIGCONT))return 56;
    puts("consumer=continued");
    usleep(200000);
#endif
    wakelock_lock(guard, -1);
    wakelock_block_suspend();
    wakelock_unlock(guard);
    long long delta=ms(CLOCK_BOOTTIME)-t-(ms(CLOCK_MONOTONIC)-a);
    printf("backend_suspended_ms=%lld\n",delta);
    if (delta<3000 || delta>8300 || strcmp(readval(mode),"off") ||
        strcmp(readval(counter),"1") || strstr(readval("/sys/power/wake_lock"),guard)) return 47;
    puts("mce_model=auto|guard=released|autosleep=off|success=1");
    return 0;
}
