/* SPDX-License-Identifier: GPL-2.0-only */
#include <assert.h>
#include <stdio.h>
#include "boot-state.h"
static void set(struct boot_snapshot *s,unsigned i,const char *value) { snprintf(s->active[i],sizeof s->active[i],"%s",value); }
int main(void)
{
    struct boot_snapshot s={0};struct boot_status r;
    for(unsigned i=0;i<UNIT_COUNT;i++)set(&s,i,"inactive");
    for(unsigned seconds=0;seconds<90;seconds+=7){r=boot_evaluate(&s,seconds);assert(r.stage==0&&!r.done&&!r.failed&&!r.slow);}
    assert(boot_evaluate(&s,120).stage==0); /* Time alone never advances progress. */
    unsigned order[]={GRAPHICS_PREP,SENSOR_PREP,ANDROID,HWC_SESSION};
    for(unsigned i=0;i<4;i++){
        set(&s,order[i],"activating");assert(boot_evaluate(&s,10+i).stage==i);
        set(&s,order[i],"active");r=boot_evaluate(&s,10+i);assert(r.stage==i+1&&!r.done);
    }
    set(&s,DISPLAY,"active");assert(!boot_evaluate(&s,40).done);
    s.wayland_socket=true;set(&s,DISPLAY,"inactive");assert(!boot_evaluate(&s,41).done);
    set(&s,DISPLAY,"active");assert(boot_evaluate(&s,42).done);
    s.wayland_socket=false;
    for(unsigned i=0;i<UNIT_COUNT;i++){
        set(&s,i,"failed");r=boot_evaluate(&s,43);assert(r.failed&&!r.done&&r.unit==boot_units[i]);
        set(&s,i,"active");
    }
    r=boot_evaluate(&s,90);assert(r.slow&&!r.failed&&!r.timed_out);
    r=boot_evaluate(&s,420);assert(r.slow&&r.timed_out&&!r.failed);
    for(unsigned i=0;i<UNIT_COUNT;i++)set(&s,i,"unknown");
    r=boot_evaluate(&s,30);assert(r.stage==0&&!r.done&&!r.failed);
    assert(!strcmp(boot_stage_text(4),"Loading the desktop"));
    assert(!strcmp(boot_stage_caption(4),"正在载入桌面"));
    assert(!strcmp(boot_error_caption(boot_units[HWC_SESSION]),"显示服务启动失败"));
    r=boot_wait_for_present((struct boot_status){.done=true,.stage=5},420);
    assert(!r.done&&r.stage==4&&r.slow&&r.timed_out);
    puts("boot_feedback_state_tests=ready|contracts=time-not-progress,ordered-stages,two-signal-handoff,all-critical-failures,slow,timeout,missing-bus");
    return 0;
}
