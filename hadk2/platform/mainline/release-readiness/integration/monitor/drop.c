// SPDX-License-Identifier: MIT
// The private MCE and DSME instances can only be started by the isolated
// PID 1 after private mounts and chroot. No power-management capabilities.
#define _GNU_SOURCE
#include <sys/prctl.h>
#include <sys/syscall.h>
#include <sys/resource.h>
#include <linux/capability.h>
#include <grp.h>
#include <unistd.h>
#include <stdio.h>
#include <stdlib.h>
int main(void)
{
    struct rlimit zero={0,0};
    if (getpid()!=1 || access("/run/marble-test-only",R_OK) ||
        !access("/sys/power",F_OK) || !access("/dev/input/event0",F_OK) ||
        !access("/run/dbus/system_bus_socket",F_OK)) return 2;
    /* Keep only the production MCE permission needed to open procfs
     * pressure/memory (0664, uid/gid 1000). Never retain SYS_RESOURCE,
     * SYS_ADMIN, SYS_BOOT, KILL, SYS_PTRACE or BLOCK_SUSPEND. */
    if (setrlimit(RLIMIT_CORE,&zero) || prctl(PR_SET_NO_NEW_PRIVS,1,0,0,0) ||
        setgroups(0,NULL))return 3;
    for (int i=0;i<64;i++)
        if (i!=CAP_DAC_OVERRIDE && prctl(PR_CAPBSET_READ,i,0,0,0)==1 && prctl(PR_CAPBSET_DROP,i,0,0,0)) return 4;
    struct __user_cap_header_struct hdr={_LINUX_CAPABILITY_VERSION_3,0};
    struct __user_cap_data_struct cap[2]={{0}};
    cap[0].effective=cap[0].permitted=1U<<CAP_DAC_OVERRIDE;
    if (syscall(SYS_capset,&hdr,cap))return 5;
    char *env[]={"PATH=/usr/sbin:/usr/bin:/sbin:/bin","HOME=/tmp","LC_ALL=C",
        "DBUS_SYSTEM_BUS_ADDRESS=unix:path=/run/dbus/system_bus_socket",NULL};
    char *args[]={"/bin/sh","/run/query",NULL};
    execve(args[0],args,env);
    perror("execve");return 6;
}
