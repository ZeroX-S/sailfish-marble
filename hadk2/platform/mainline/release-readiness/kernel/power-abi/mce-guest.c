// SPDX-License-Identifier: LGPL-2.1-only
// Deliberately refuses to operate outside the diskless ARM virt test guest.
#include "libwakelock.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static char data[4096];
static const char *readval(const char *p)
{
    FILE *f=fopen(p, "rb");
    if (!f) { perror(p); exit(10); }
    size_t n=fread(data,1,sizeof(data)-1,f);
    if (ferror(f) || n>=sizeof(data)-1) exit(11);
    fclose(f);
    data[n]=0;
    data[strcspn(data,"\n")]=0;
    return data;
}
static int locked(const char *name)
{
    return strstr(readval("/sys/power/wake_lock"),name)!=NULL;
}
static void check(int ok,const char *test)
{
    if (!ok) { fprintf(stderr,"mce_guest_failed=%s|last=%s\n",test,data); exit(12); }
}
int main(void)
{
    if (strcmp(readval("/sys/firmware/devicetree/base/compatible"),"linux,dummy-virt") ||
        !strstr(readval("/proc/cmdline"),"marble_pm_guest=1") || getppid()!=1)
        return 9;
    if (access("/sys/power/autosleep",F_OK)) {
        check(access("/sys/power/wake_lock",F_OK)!=0 && access("/sys/power/wake_unlock",F_OK)!=0,"partial");
        check(lwl_probe()==SUSPEND_TYPE_NONE,"absent");
        puts("mce_backend=none|missing=3");return 0;
    }
    check(!strcmp(readval("/sys/power/autosleep"),"off"),"initial");
    check(lwl_probe()==SUSPEND_TYPE_AUTO,"policy");
    wakelock_lock("marble_guard",-1);
    check(locked("marble_guard"),"guard");
    wakelock_lock("marble_expire",250000000LL);
    check(locked("marble_expire"),"timeout set");
    for (int i=0;i<150 && locked("marble_expire");i++) usleep(10000);
    check(!locked("marble_expire") && locked("marble_guard"),"expired");
    check(strstr(readval("/sys/power/state"),"mem")!=NULL,"mem state");
    // Kernel autosleep_store translates "mem" via mem_sleep_current.
    // A diskless virt machine reports only s2idle, whose state is "freeze".
    check(!strcmp(readval("/sys/power/mem_sleep"),"[s2idle]"),"guest sleep selection");
    wakelock_allow_suspend();
    check(!strcmp(readval("/sys/power/autosleep"),"freeze") && locked("marble_guard"),"mem");
    wakelock_block_suspend();
    check(!strcmp(readval("/sys/power/autosleep"),"off"),"off");
    wakelock_unlock("marble_guard");
    check(!locked("marble_guard"),"released");
    wakelock_block_suspend_until_exit();
    wakelock_allow_suspend();
    check(!strcmp(readval("/sys/power/autosleep"),"off"),"blocked after exit");
    check(!strcmp(readval("/sys/power/suspend_stats/success"),"0"),"unexpected suspend");
    puts("mce_backend=auto|requested=mem|mem_sleep=s2idle|autosleep=off-freeze-off|guard=released|timed_lock=expired|suspends=0");
    return 0;
}
