// SPDX-License-Identifier: GPL-2.0-only
/* Test the real 7.2.8 routines and Sailfish DSME source in one translation
 * unit. The only backend is memory. No SMCCC instruction or device access. */
#define _GNU_SOURCE
#include <assert.h>
#include <stdint.h>
#include <errno.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <fcntl.h>
#include <string.h>
#include <unistd.h>
#include <sys/ioctl.h>
#include <linux/watchdog.h>
#ifdef NDEBUG
#error Assertions required
#endif

#include "discovery.inc"

struct watchdog_device { struct device *parent; unsigned timeout,max_timeout,min_timeout;
    bool active;const void *info,*ops; };
static struct watchdog_device w;
static struct platform_device pd;
static int gunyah_wdt_info,gunyah_wdt_ops;
static bool hardware,patched,test_file_present,opened,allow_close;
static unsigned deadline_ms,programs,enables,disables,pings,misses,failop,total_ops;
static int status_outcome,registered_core,fd_index,timeout_set,write_again;
static const char *rd_flags;
#define watchdog_active(ptr) ((ptr)->active)
#define platform_set_drvdata(p,d) ((p)->dev.data=(d))
#define devm_kzalloc(dev,n,flags) ((void)(dev),assert((n)==sizeof(w)),&w)
#define watchdog_set_restart_priority(ptr,n) ((void)(ptr),assert(!(n)))
#define dev_err_probe(dev,err,...) ((void)(dev),(err))
static int devm_watchdog_register_device(struct device *d,struct watchdog_device *wd) {
    assert(d->data==wd && wd->parent==d);
    registered_core++;
    return 0;
}
#define BIT(n) (1u<<(n))
#define ARM_SMCCC_CALL_VAL(type,width,owner,number) (number)
#include "constants.inc"
static int fake_transport(unsigned fn,unsigned arg1,unsigned arg2) {
    total_ops++;
    if(fn==GUNYAH_WDT_STATUS)return gunyah_error_remap(status_outcome);
    if(fn==GUNYAH_WDT_CONTROL){
        assert(!arg2);
        if(arg1==WDT_CTRL_DISABLE) {
            disables++;
            if(failop==1)return -EIO;
            if(!hardware)return -EINVAL;
            hardware=false;
        } else {
            assert(arg1==WDT_CTRL_ENABLE);
            enables++;
            if(failop==3)return -EIO;
            if(!deadline_ms || hardware)return -EINVAL;
            hardware=true;
        }
    } else if(fn==GUNYAH_WDT_SET_TIME){
        assert(arg1==arg2 && !hardware);
        programs++;
        if(failop==2)return -EIO;
        if(arg1<1000 || arg1>32000)return -EINVAL;
        deadline_ms=arg1;
    } else {
        assert(fn==GUNYAH_WDT_PING && !arg1 && !arg2);
        if(!hardware || failop==4){misses++;return -EIO;}
        pings++;
    }
    return 0;
}
#define gunyah_wdt_call fake_transport
#include "driver-old.inc"
#include "driver-new.inc"
#undef gunyah_wdt_call

static int drv_probe(void) {return patched?new_probe(&pd):old_probe(&pd);}
static int drv_start(void) {return patched?new_start(&w):old_start(&w);}
static int drv_stop(void) {return patched?new_stop(&w):old_stop(&w);}
static int drv_ping(void) {return patched?new_ping(&w):old_ping(&w);}
static int drv_suspend(void) {return patched?new_suspend(&pd.dev):old_suspend(&pd.dev);}
static int drv_resume(void) {return patched?new_resume(&pd.dev):old_resume(&pd.dev);}
static int drv_timeout(unsigned n) {
    if(n<w.min_timeout || n>w.max_timeout)return -EINVAL;
    return patched?new_set_timeout(&w,n):old_set_timeout(&w,n);
}
static void reset(bool revision) {
    memset(&w,0,sizeof w);memset(&pd,0,sizeof pd);
    hardware=opened=allow_close=false;
    deadline_ms=programs=enables=disables=pings=misses=total_ops=0;
    failop=status_outcome=registered_core=fd_index=timeout_set=write_again=0;
    test_file_present=true;rd_flags=NULL;patched=revision;
}
static void supported(void) {
    assert(!drv_probe() && registered_core==1 && w.min_timeout==1 && w.max_timeout==32);
    assert(!w.active && !hardware && w.timeout==32);
}
static int mock_open(const char *path,int flags) {
    const char *selected[]={"/dev/watchdog","/dev/watchdog0","/dev/watchdog1"};
    assert(flags==O_RDWR);
    if(!test_file_present || strcmp(path,selected[fd_index])){errno=ENOENT;return -1;}
    assert(!opened && !drv_start() && hardware);
    opened=w.active=true;
    return 123;
}
static int mock_ioctl(int fd,unsigned long cmd,int *n){
    assert(fd==123 && opened && cmd==WDIOC_SETTIMEOUT);
    timeout_set=*n;return drv_timeout(*n);
}
static ssize_t mock_write(int fd,const void *ptr,size_t n) {
    if(fd==STDERR_FILENO)return n;
    assert(opened && fd==123 && n==1);
    char ch=*(const char *)ptr;
    assert(ch=='*' || ch=='V');
    if(write_again){write_again=0;errno=EAGAIN;return -1;}
    allow_close=ch=='V';
    if(drv_ping()) {errno=EIO;return -1;}
    return 1;
}
static int mock_close(int fd) {
    assert(fd==123 && allow_close && opened);
    if(hardware)assert(!drv_stop());
    opened=w.active=false;
    return 0;
}
static const char *dsme_rd_mode_get_flags(void) {return rd_flags;}
#define ME "mock: "
#define open mock_open
#define close mock_close
#define write mock_write
#define ioctl mock_ioctl
#define fprintf(...) ((void)0)
#include "dsme.inc"
#undef fprintf
#undef open
#undef close
#undef write
#undef ioctl

static void cycle(bool revision,int index,int rounds) {
    reset(revision);supported();fd_index=index;
    assert(DSME_SHORTEST_WD_PERIOD==20 && DSME_HEARTBEAT_INTERVAL==12);
    assert(dsme_wd_init());
    assert(dsme_wd_is_wd_fd(123) && hardware && timeout_set==20 && deadline_ms==20000);
    write_again=1;dsme_wd_kick();
    dsme_wd_kick_from_sighnd();
    assert(pings==2 && !misses);
    for(int i=0;i<rounds;i++){
        assert(!drv_suspend() && w.active && !hardware);
        unsigned count=disables;
        int rc=drv_resume();
        assert(!rc);
        dsme_wd_kick();
        dsme_wd_kick_from_sighnd();
        if(!revision) {
            assert(!hardware && disables==count+1 && pings==2 && misses==2);
        } else {
            assert(hardware && disables==count && deadline_ms==20000 && pings==(unsigned)(4+2*i) && !misses);
        }
    }
    printf("cycle=%s|alias=%d|period_s=%d|rounds=%d|armed_model=%d|pings=%u|misses=%u\n",
        revision?"candidate":"baseline",index,timeout_set,rounds,hardware,pings,misses);
    dsme_wd_quit();
    assert(!dsme_wd_is_wd_fd(123) && !hardware && !opened && allow_close);
}
static void failures(void){
    for(int ver=0;ver<2;ver++) {
        reset(ver);status_outcome=-1;assert(drv_probe()==-ENODEV && !registered_core && !disables);
        reset(ver);status_outcome=1;assert(drv_probe()==-EINVAL && !registered_core && !disables);
        reset(ver);supported();
        unsigned before=total_ops;
        assert(!drv_suspend() && !drv_resume() && total_ops==before);
        assert(!drv_timeout(1) && !drv_timeout(32) && drv_timeout(0)==-EINVAL && drv_timeout(33)==-EINVAL);
        assert(total_ops==before);
        test_file_present=false;
        assert(!dsme_wd_init() && !opened);
        test_file_present=true;rd_flags="no-omap-wd";
        assert(!dsme_wd_init() && total_ops==before);
        for(int fault=1;fault<=4;fault++){
            reset(ver);supported();
            assert(dsme_wd_init());
            int rc;
            if(fault==1){failop=1;rc=drv_suspend();assert(hardware);}
            else if(fault==4){failop=4;rc=drv_ping();assert(misses==1);}
            else{assert(!drv_suspend());failop=fault;rc=drv_resume();assert(!hardware);}
            assert(rc==((ver || fault==4)?-EIO:0));
            printf("fault=%s|op=%d|rc=%d|armed_model=%d\n",ver?"candidate":"baseline",fault,rc,hardware);
            failop=0;dsme_wd_quit();
        }
    }
}
int main(void){
    routes();failures();
    for(int i=0;i<3;i++){cycle(false,i,1);cycle(true,i,64);}
    puts("fixture=complete|io=memory|real_devices=0|firmware_calls=0|physical_suspend=0");
    return 0;
}
