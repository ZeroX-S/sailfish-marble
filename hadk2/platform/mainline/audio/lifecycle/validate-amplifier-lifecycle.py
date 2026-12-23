#!/usr/bin/env python3
"""Exercise actual codec lifecycle/register functions without an audio device."""
import argparse
from pathlib import Path
import re
import subprocess
import tempfile

p = argparse.ArgumentParser()
p.add_argument('source', type=Path)
p.add_argument('header', type=Path)
p.add_argument('lifecycle', type=Path)
p.add_argument('--cc', default='cc')
a = p.parse_args()
s = a.source.read_text()
header = a.header.read_text().split('struct aw88261 {', 1)[0] + '\n#endif\n'
functions = []
for name in ['aw88261_marble_attenuation', 'aw88261_dev_set_volume',
             'aw88261_dev_i2s_tx_enable', 'aw88261_dev_pwd',
             'aw88261_dev_amppd', 'aw88261_dev_mute']:
    m = re.search(r'^static [^\n]*\b' + name + r'\(', s, re.M)
    assert m, name
    functions.append(s[m.start():s.index('\n}', m.start()) + 2])
prelude = r'''
#include <assert.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <errno.h>
typedef uint32_t u32;
typedef uint16_t u16;
typedef uint8_t u8;
#define BIT(n) (1U << (n))
#define GENMASK(h,l) ((~0U >> (31-(h))) & (~0U << (l)))
#define min(a,b) ((a)<(b)?(a):(b))
#define max(a,b) ((a)>(b)?(a):(b))
#define READ_ONCE(v) (v)
#define WRITE_ONCE(v,x) ((v)=(x))
#define dev_err(...) ((void)0)
#define dev_dbg(...) ((void)0)
#define msecs_to_jiffies(v) ((unsigned long)(v))
#define time_after_eq(a,b) ((long)((a)-(b))>=0)
#define SND_SOC_DAPM_PRE_PMU 1
#define SND_SOC_DAPM_POST_PMD 8
#define SNDRV_PCM_TRIGGER_START 1
#define SNDRV_PCM_TRIGGER_STOP 0
#define SNDRV_PCM_TRIGGER_RESUME 6
#define SNDRV_PCM_TRIGGER_SUSPEND 7
#define SNDRV_PCM_TRIGGER_PAUSE_PUSH 3
#define SNDRV_PCM_TRIGGER_PAUSE_RELEASE 4
static unsigned long jiffies;
static bool atomic_context;
static unsigned int lock_depth;
static void mutex_lock(int *m) {(void)m;assert(!atomic_context && !lock_depth);lock_depth++;}
static void mutex_unlock(int *m) {(void)m;assert(lock_depth==1);lock_depth--;}
static void usleep_range(unsigned int lo,unsigned int hi) {
    assert(!atomic_context && hi>=lo);jiffies+=(lo+999)/1000;
}
static bool of_machine_is_compatible(const char *n) {return !strcmp(n,"xiaomi,marble");}
struct regmap {unsigned int words[128],writes[128],reads[128];int fail_read,fail_write;};
struct aw88261;
struct delayed_work {bool pending;unsigned long due;};
static void *system_dfl_wq;
static bool queue_delayed_work(void *q,struct delayed_work *w,unsigned long delay) {
    (void)q;if(w->pending)return false;w->pending=true;w->due=jiffies+delay;return true;
}
static bool mod_delayed_work(void *q,struct delayed_work *w,unsigned long delay) {
    (void)q;w->pending=true;w->due=jiffies+delay;return true;
}
static void cancel_delayed_work_sync(struct delayed_work *w) {
    assert(!atomic_context && !lock_depth);w->pending=false;
}
struct aw_volume_desc {unsigned int ctl_volume,init_volume,mute_volume;};
struct aw_prof_desc {int id;};
struct aw_prof_info {int count;const char **prof_name_list;struct aw_prof_desc *prof_desc;};
struct aw_device {struct regmap *regmap;int chip_id,prof_index,prof_cur,status,fw_status;void *dev;struct aw_volume_desc volume_desc;struct aw_prof_info prof_info;};
'''
state = r'''
struct aw88261 {
 struct aw_device *aw_pa;struct regmap *regmap;int lock;
 struct delayed_work start_work;bool playback_active,playback_triggered,stream_muted,suspended,profile_dirty;
 bool phase_sync;unsigned int amppd_st,mute_st,start_attempts,generation;
 unsigned long start_deadline;enum aw88263s_power_state power_state;
};
static struct aw88261 *current_codec;
static unsigned int firmware_loads,unmute_writes,bus_writes;
static bool last_force;
static int firmware_error;
static int cancel_hook;
static unsigned long last_hmute_time,last_amppd_time;
static int regmap_read(struct regmap *m,unsigned int r,unsigned int *v) {
    assert(!atomic_context && r<128);m->reads[r]++;
    if((int)r==m->fail_read)return -EIO;
    *v=m->words[r];return 0;
}
static int regmap_write(struct regmap *m,unsigned int r,unsigned int v) {
    assert(!atomic_context && r<128);
    if((int)r==m->fail_write)return -EIO;
    unsigned int previous=m->words[r];m->words[r]=v&0xffff;m->writes[r]++;bus_writes++;
    if(r==5 && (v&0x10))last_hmute_time=jiffies;
    if(r==4 && (v&2))last_amppd_time=jiffies;
    if(cancel_hook==1 && r==5 && (v&0xffc0)!=0xf000 && (v&0x10)) {
        current_codec->playback_triggered=false;cancel_hook=0;
    }
    if(r==5 && !(v&0x10) && (previous&0x10)) {
        unmute_writes++;
        if(cancel_hook==2){current_codec->playback_triggered=false;cancel_hook=0;}
    }
    return 0;
}
static int regmap_update_bits(struct regmap *m,unsigned int r,unsigned int mask,unsigned int v) {
    unsigned int previous;int ret=regmap_read(m,r,&previous);if(ret)return ret;
    return regmap_write(m,r,(previous&~mask)|(v&mask));
}
/* Firmware/profile loading is an external dependency; assert its hardware preconditions. */
static int aw88261_reg_update(struct aw88261 *aw,bool force) {
    struct regmap *m=aw->regmap;last_force=force;
    assert(lock_depth==1 && !atomic_context);
    assert((m->words[4]&3)==3 && (m->words[5]&0x10));
    if(firmware_error)return firmware_error;
    if(!force && aw->aw_pa->prof_cur==aw->aw_pa->prof_index)return 0;
    firmware_loads++;
    m->words[4]=0xb443;m->words[5]=0x05b9;m->words[6]=0x94e9;m->words[7]=0x007d;
    aw->aw_pa->prof_cur=aw->aw_pa->prof_index;return 0;
}
'''
tests = r'''
static struct regmap bus;
static struct aw_device dev;
static struct aw88261 codec;
static const char *profile_names[]={"Music","Receiver"};
static struct aw_prof_desc profiles[]={{0},{1}};
static unsigned int groups;
static void reset_fixture(void) {
    assert(!lock_depth);memset(&bus,0,sizeof bus);memset(&dev,0,sizeof dev);memset(&codec,0,sizeof codec);
    bus.fail_read=bus.fail_write=-1;bus.words[0]=AW88263S_CHIP_ID;bus.words[4]=0xb443;bus.words[5]=0xf039;
    dev.regmap=&bus;dev.chip_id=AW88263S_CHIP_ID;dev.fw_status=AW88261_DEV_FW_OK;
    dev.volume_desc=(struct aw_volume_desc){60,0,720};dev.prof_info=(struct aw_prof_info){2,profile_names,profiles};
    codec.aw_pa=&dev;codec.regmap=&bus;codec.stream_muted=true;codec.profile_dirty=true;codec.phase_sync=true;
    current_codec=&codec;firmware_loads=unmute_writes=bus_writes=0;firmware_error=cancel_hook=0;
    atomic_context=false;jiffies=0;last_hmute_time=last_amppd_time=0;
}
static void run_one(void) {
    assert(codec.start_work.pending);if(jiffies<codec.start_work.due)jiffies=codec.start_work.due;
    codec.start_work.pending=false;aw88263s_start_work(&codec);
}
static void trigger(int cmd) {
    atomic_context=true;assert(aw88263s_trigger(&codec,cmd)==0);atomic_context=false;
}
static void prepare_unmute(void) {
    assert(aw88263s_playback_event(&codec,SND_SOC_DAPM_PRE_PMU)==0);
    assert(codec.power_state==AW88263S_PREPARED && bus.words[5]&0x10);
    assert(aw88263s_mute_stream(&codec,false)==0);
    assert(!codec.start_work.pending); /* No output until actual PCM START. */
}
static void start_running(void) {
    prepare_unmute();bus.words[1]=0x0311;trigger(SNDRV_PCM_TRIGGER_START);run_one();
    assert(codec.power_state==AW88263S_RUNNING && dev.status==AW88261_DEV_PW_ON);
    assert(bus.words[5]==0x1329 && (bus.words[4]&3)==0);
}
static void assert_safe(void) {
    assert((bus.words[5]&0x10) || (bus.words[4]&3));
    assert(dev.status==AW88261_DEV_PW_OFF);
}
int main(void) {
    reset_fixture();prepare_unmute();assert(firmware_loads==1 && unmute_writes==0);groups++;
    bus.words[1]=0;trigger(SNDRV_PCM_TRIGGER_START);run_one();
    assert(codec.power_state==AW88263S_WAIT_PLL && codec.start_work.pending && !unmute_writes);
    for(int i=0;i<3;i++){run_one();}
    assert(firmware_loads==1); /* Retries must not reset/reload ACF. */
    bus.words[1]=0x11;run_one();assert(codec.power_state==AW88263S_WAIT_SYSST && !unmute_writes);groups++;
    bus.words[1]=0x311;run_one();assert(codec.power_state==AW88263S_RUNNING && unmute_writes==1);groups++;
    trigger(SNDRV_PCM_TRIGGER_STOP);run_one();assert_safe();
    assert(last_amppd_time>=last_hmute_time+5);assert(aw88263s_playback_event(&codec,SND_SOC_DAPM_POST_PMD)==0);
    assert(!codec.start_work.pending);groups++;

    reset_fixture();prepare_unmute();trigger(SNDRV_PCM_TRIGGER_START);bus.words[1]=0;run_one();
    assert(aw88263s_component_suspend(&codec)==0);assert_safe();assert(!codec.start_work.pending);
    unsigned int writes=bus_writes;aw88263s_start_work(&codec);assert(bus_writes==writes);groups++;
    assert(aw88263s_set_target_volume(&codec,100)==1);assert(bus_writes==writes && dev.volume_desc.ctl_volume==100);groups++;
    codec.phase_sync=false;assert(aw88263s_component_resume(&codec)==0);assert(bus_writes==writes && codec.profile_dirty);
    assert(aw88263s_mute_stream(&codec,false)==0);assert(!codec.start_work.pending && unmute_writes==0);groups++;
    assert(aw88263s_playback_event(&codec,SND_SOC_DAPM_PRE_PMU)==0);assert(last_force && firmware_loads==2);
    bus.words[1]=0x311;trigger(SNDRV_PCM_TRIGGER_START);run_one();assert(codec.power_state==AW88263S_RUNNING);groups++;

    reset_fixture();assert(aw88263s_mute_stream(&codec,false)==0);writes=bus_writes;
    trigger(SNDRV_PCM_TRIGGER_START);assert(!codec.start_work.pending && bus_writes==writes);
    assert(aw88263s_playback_event(&codec,SND_SOC_DAPM_PRE_PMU)==0);
    bus.words[1]=0x311;assert(codec.start_work.pending);run_one();assert(codec.power_state==AW88263S_RUNNING);groups++;

    reset_fixture();start_running();
    assert(aw88263s_playback_event(&codec,SND_SOC_DAPM_POST_PMD)==0);assert_safe();
    assert(codec.playback_triggered && !codec.stream_muted);
    assert(aw88263s_playback_event(&codec,SND_SOC_DAPM_PRE_PMU)==0);
    assert(codec.start_work.pending);run_one();assert(codec.power_state==AW88263S_RUNNING);groups++;

    reset_fixture();prepare_unmute();trigger(SNDRV_PCM_TRIGGER_START);jiffies=codec.start_deadline;run_one();
    assert_safe();assert(codec.power_state==AW88263S_FAULT && codec.profile_dirty && !codec.start_work.pending);groups++;
    reset_fixture();prepare_unmute();trigger(SNDRV_PCM_TRIGGER_START);bus.words[1]=0x311|BIT(11);run_one();
    assert_safe();assert(codec.power_state==AW88263S_FAULT && !unmute_writes && !codec.start_work.pending);groups++;
    reset_fixture();prepare_unmute();trigger(SNDRV_PCM_TRIGGER_START);bus.fail_read=1;run_one();
    assert_safe();assert(codec.power_state==AW88263S_FAULT && codec.profile_dirty);groups++;
    reset_fixture();firmware_error=-EIO;assert(aw88263s_playback_event(&codec,SND_SOC_DAPM_PRE_PMU)==-EIO);
    assert_safe();assert(!codec.playback_active && codec.profile_dirty && !codec.start_work.pending);groups++;
    reset_fixture();bus.words[0]=0;assert(aw88263s_playback_event(&codec,SND_SOC_DAPM_PRE_PMU)==-ENODEV);
    assert_safe();assert(!firmware_loads);groups++;

    reset_fixture();prepare_unmute();trigger(SNDRV_PCM_TRIGGER_START);bus.words[1]=0x311;cancel_hook=1;run_one();
    assert_safe();assert(!unmute_writes && !codec.start_work.pending);groups++;
    reset_fixture();prepare_unmute();trigger(SNDRV_PCM_TRIGGER_START);bus.words[1]=0x311;cancel_hook=2;run_one();
    assert_safe();assert(unmute_writes==1 && !codec.start_work.pending);groups++;
    reset_fixture();start_running();writes=bus_writes;assert(aw88263s_set_target_volume(&codec,80)==1);
    assert(bus_writes==writes+1);bus.fail_write=5;assert(aw88263s_set_target_volume(&codec,90)==-EIO);
    assert(dev.volume_desc.ctl_volume==80);groups++;
    reset_fixture();start_running();assert(aw88263s_component_suspend(&codec)==0);assert_safe();
    assert(aw88263s_component_resume(&codec)==0);assert(!codec.playback_triggered && !codec.playback_active && !codec.start_work.pending);
    assert(aw88263s_mute_stream(&codec,false)==0);assert_safe();groups++;
    for(int cycle=0;cycle<100;cycle++) {
        reset_fixture();start_running();trigger(SNDRV_PCM_TRIGGER_SUSPEND);
        assert(aw88263s_component_suspend(&codec)==0);assert_safe();
        assert(aw88263s_component_resume(&codec)==0);prepare_unmute();
        bus.words[1]=0x311;trigger(SNDRV_PCM_TRIGGER_START);run_one();
        trigger(SNDRV_PCM_TRIGGER_STOP);assert(aw88263s_playback_event(&codec,SND_SOC_DAPM_POST_PMD)==0);
        assert_safe();assert(!codec.start_work.pending);
    }
    groups++;assert(!lock_depth);
    printf("amplifier_lifecycle_test=ready|groups=%u|power_cycles=100|clock_ready_before_unmute=yes|start_gate=yes|late_cancel=handled|suspend_cache=invalidated|trigger_atomic=yes|sound_devices=0\n",groups);
}
'''
with tempfile.TemporaryDirectory(prefix='aw88263s-lifecycle-test-') as d:
    root=Path(d)
    (root/'test.c').write_text(prelude+header+state+'\n'.join(functions)+a.lifecycle.read_text()+tests)
    cmd=[a.cc,'-std=gnu11','-O1','-g','-Wall','-Wextra','-Werror','-Wno-unused-function',
         '-fsanitize=address,undefined',str(root/'test.c'),'-o',str(root/'test')]
    subprocess.run(cmd,check=True)
    subprocess.run([str(root/'test')],check=True)
