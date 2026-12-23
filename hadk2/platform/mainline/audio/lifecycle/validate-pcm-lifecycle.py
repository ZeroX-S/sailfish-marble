#!/usr/bin/env python3
"""Compile actual PCM lifecycle functions against a bounded, silent ALSA/DSP fixture."""
import argparse
from pathlib import Path
import re
import subprocess
import tempfile

p=argparse.ArgumentParser()
p.add_argument('source',type=Path)
p.add_argument('baseline',type=Path)
p.add_argument('--cc',default='cc')
p.add_argument('--previous',type=Path)
a=p.parse_args();source=a.source.read_text();baseline=a.baseline.read_text()
def function(s,name):
    m=re.search(r'^static [^\n]*\b'+re.escape(name)+r'\(',s,re.M)
    assert m,name
    # A queue helper has a forward declaration as well.
    if s.find(';',m.start(),s.index('{',m.start()))!=-1:
        m=re.search(r'^static [^\n]*\b'+re.escape(name)+r'\([^;]+?\n\{',s,re.M)
        assert m,name
    return s[m.start():s.index('\n}',m.start())+2]
for name in ['q6apm_dai_hardware_capture','q6apm_dai_hardware_playback']:
    body=source[source.index('static const struct snd_pcm_hardware '+name):]
    body=body[:body.index('\n};')]
    assert 'SNDRV_PCM_INFO_RESUME' not in body and 'SNDRV_PCM_INFO_PAUSE' not in body
# The native voice frontend is a different PCM protocol and stays byte-identical.
def voice_block(s):
    m=re.search(r'^static const struct snd_pcm_hardware marble_voice_pcm',s,re.M);assert m
    return s[m.start():s.index('\n};',m.start())+3]
assert voice_block(source)==voice_block(baseline)
prelude=r'''
#include <assert.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <errno.h>
typedef unsigned long snd_pcm_uframes_t;
typedef long snd_pcm_sframes_t;
#define min_t(t,a,b) ((t)(a)<(t)(b)?(t)(a):(t)(b))
#define dev_err(dev,...) ((void)(dev))
#ifndef EBADFD
#define EBADFD 77
#endif
#define NO_TIMESTAMP 0
#define SND_AUDIOCODEC_PCM 1
#define SNDRV_PCM_STREAM_PLAYBACK 0
#define SNDRV_PCM_STREAM_CAPTURE 1
#define SNDRV_PCM_STATE_OPEN 0
#define SNDRV_PCM_STATE_SETUP 1
#define SNDRV_PCM_STATE_PREPARED 2
#define SNDRV_PCM_STATE_RUNNING 3
#define SNDRV_PCM_STATE_XRUN 4
#define SNDRV_PCM_STATE_DRAINING 5
#define SNDRV_PCM_STATE_PAUSED 6
#define SNDRV_PCM_STATE_SUSPENDED 7
#define SNDRV_PCM_TRIGGER_START 1
#define SNDRV_PCM_TRIGGER_STOP 0
#define SNDRV_PCM_TRIGGER_RESUME 6
#define SNDRV_PCM_TRIGGER_SUSPEND 7
#define SNDRV_PCM_TRIGGER_PAUSE_PUSH 3
#define SNDRV_PCM_TRIGGER_PAUSE_RELEASE 4
#define SNDRV_PCM_IOCTL1_RESET 0
#define APM_CLIENT_EVENT_WATERMARK_EVENT 1
#define APM_CLIENT_EVENT_CMD_EOS_DONE 2
#define APM_CLIENT_EVENT_DATA_WRITE_DONE 3
#define APM_CLIENT_EVENT_DATA_READ_DONE 4
#define Q6APM_STREAM_IDLE 0
#define Q6APM_STREAM_STOPPED 1
#define Q6APM_STREAM_RUNNING 2
#define Q6APM_STREAM_READY 3
struct device {int ignored;};
struct q6apm_dai_data {int ignored;};
struct graph_data {int hw_ptr;};
struct q6apm_graph {
 struct graph_data rx_data,tx_data;
 bool running,allocated,push_pull,held[8];unsigned int index,periods;
 unsigned int fifo[100000],head,tail,sends,overwrites,reads,stops,allocs,frees,starts;
 int fail_send,stop_error,alloc_error,format_error,start_error,read_error;
};
struct sh_mem_pull_push_mode_position_buffer {uint32_t frame_counter,index;};
struct q6apm_dai_rtd {
 struct snd_pcm_substream *substream;struct q6apm_graph *graph;struct device *dev;
 struct sh_mem_pull_push_mode_position_buffer *pos_buffer;
 unsigned long phys,pos_phys;unsigned int pcm_size,push_pull_size,pcm_count,periods;
 uint16_t bits_per_sample;uint32_t last_pos_index;
 snd_pcm_uframes_t queue_ptr;unsigned int in_flight;bool graph_faulted,position_valid;int state;
};
struct fake_control {snd_pcm_uframes_t appl_ptr;};
struct fake_status {snd_pcm_uframes_t hw_ptr;};
struct snd_pcm_runtime {
 struct q6apm_dai_rtd *private_data;struct fake_control *control;struct fake_status *status;
 snd_pcm_uframes_t period_size,buffer_size,boundary;unsigned int periods,rate,channels;int state;
};
struct fake_rtd {bool voice;};
struct snd_pcm_substream {struct snd_pcm_runtime *runtime;int stream;struct fake_rtd rtd;};
struct snd_soc_component {struct device *dev;struct q6apm_dai_data *pdata;};
struct audioreach_module_config {
 int direction;unsigned int sample_rate;uint16_t bit_width,num_channels;unsigned int fmt;
 unsigned int must_be_zero;unsigned char channel_map[32];
};
static unsigned int lock_depth,period_events,xruns;
static bool stop_threshold_enabled;
static struct snd_soc_component *pointer_component;
static snd_pcm_uframes_t q6apm_dai_pointer(struct snd_soc_component *,struct snd_pcm_substream *);
#define READ_ONCE(v) (v)
static int q6apm_get_hw_pointer(struct q6apm_graph *g,int stream) {
 return stream==SNDRV_PCM_STREAM_PLAYBACK?g->rx_data.hw_ptr:g->tx_data.hw_ptr;
}
static snd_pcm_uframes_t bytes_to_frames(struct snd_pcm_runtime *r,unsigned int n) {return n/(r->channels*2);}

static void stream_lock(struct snd_pcm_substream *s) {(void)s;assert(!lock_depth);lock_depth=1;}
static void stream_unlock(struct snd_pcm_substream *s) {(void)s;assert(lock_depth==1);lock_depth=0;}
#define snd_pcm_stream_lock_irq(s) stream_lock(s)
#define snd_pcm_stream_unlock_irq(s) stream_unlock(s)
#define scoped_guard(kind,s) for(int guard_once=(stream_lock(s),1);guard_once;guard_once=(stream_unlock(s),0))
struct fake_guard {struct snd_pcm_substream *s;};
static struct fake_guard guard_lock(struct snd_pcm_substream *s) {stream_lock(s);return (struct fake_guard){s};}
static void guard_unlock(struct fake_guard *g) {stream_unlock(g->s);}
#define guard(kind) __attribute__((cleanup(guard_unlock))) struct fake_guard scope_guard=guard_lock
static struct fake_rtd *snd_soc_substream_to_rtd(struct snd_pcm_substream *s) {return &s->rtd;}
static bool marble_voice_fe(struct fake_rtd *r) {return r->voice;}
static struct q6apm_dai_data *snd_soc_component_get_drvdata(struct snd_soc_component *c) {return c->pdata;}
static bool q6apm_is_graph_in_push_pull_mode(struct q6apm_graph *g) {return g->push_pull;}
static bool snd_pcm_running(struct snd_pcm_substream *s) {
 return s->runtime->state==SNDRV_PCM_STATE_RUNNING || s->runtime->state==SNDRV_PCM_STATE_DRAINING;
}
static snd_pcm_sframes_t snd_pcm_playback_hw_avail(struct snd_pcm_runtime *r) {
 snd_pcm_sframes_t frames=r->control->appl_ptr-r->status->hw_ptr;if(frames<0)frames+=r->boundary;return frames;
}
static unsigned int snd_pcm_lib_period_bytes(struct snd_pcm_substream *s) {
 return s->runtime->period_size*s->runtime->channels*2;
}
static void audioreach_set_default_channel_mapping(unsigned char *map,unsigned int n) {
 for(unsigned int i=0;i<n;i++)map[i]=i+1;
}
static int q6apm_graph_stop(struct q6apm_graph *g) {
 assert(!lock_depth);g->stops++;if(g->stop_error)return g->stop_error;g->running=false;return 0;
}
static int q6apm_free_fragments(struct q6apm_graph *g,int stream) {
 (void)stream;assert(!lock_depth && !g->running);g->allocated=false;g->frees++;return 0;
}
static int q6apm_alloc_fragments(struct q6apm_graph *g,int stream,unsigned long phys,unsigned int count,unsigned int periods) {
 (void)stream;(void)phys;(void)count;assert(!lock_depth);
 if(g->alloc_error)return g->alloc_error;
 g->allocated=true;g->periods=periods;g->index=g->head=g->tail=0;memset(g->held,0,sizeof g->held);g->allocs++;return 0;
}
static int q6apm_push_pull_config(struct q6apm_graph *g,unsigned long a,unsigned long b,unsigned int size) {
 (void)g;(void)a;(void)b;(void)size;return 0;
}
static int q6apm_register_watermark_event(struct q6apm_graph *g,unsigned int bytes,unsigned int n) {
 (void)g;(void)bytes;(void)n;return 0;
}
static int q6apm_graph_media_format_pcm(struct q6apm_graph *g,struct audioreach_module_config *cfg) {
 assert(!lock_depth && cfg->sample_rate==48000 && cfg->bit_width==16 && cfg->must_be_zero==0);
 return g->format_error;
}
static int q6apm_graph_media_format_shmem(struct q6apm_graph *g,struct audioreach_module_config *cfg) {
 (void)cfg;assert(!lock_depth);return g->format_error;
}
static int q6apm_graph_prepare(struct q6apm_graph *g) {(void)g;assert(!lock_depth);return 0;}
static int q6apm_graph_start(struct q6apm_graph *g) {
 assert(!lock_depth);if(g->start_error)return g->start_error;g->running=true;g->starts++;return 0;
}
static int q6apm_read(struct q6apm_graph *g) {g->reads++;return g->read_error;}
static int q6apm_write_async(struct q6apm_graph *g,unsigned int count,int a,int b,int flags) {
 (void)count;(void)a;(void)b;(void)flags;assert(lock_depth==1 && g->running && g->allocated);
 unsigned int slot=g->index;g->index=(g->index+1)%g->periods;g->sends++;
 if(g->fail_send>0 && (int)g->sends==g->fail_send)return -EBUSY;
 if(g->held[slot])g->overwrites++;
 g->held[slot]=true;assert(g->tail<100000);g->fifo[g->tail++]=slot;return 0;
}
static int snd_pcm_stop(struct snd_pcm_substream *s,int state) {assert(lock_depth==1);s->runtime->state=state;xruns++;return 0;}
static void snd_pcm_period_elapsed_under_stream_lock(struct snd_pcm_substream *s) {
 assert(lock_depth==1);period_events++;
 if(snd_pcm_running(s)) {
  struct snd_pcm_runtime *r=s->runtime;
  snd_pcm_uframes_t pos=q6apm_dai_pointer(pointer_component,s);
  snd_pcm_sframes_t delta=pos-r->status->hw_ptr%r->buffer_size;
  if(delta<0)delta+=r->buffer_size;
  r->status->hw_ptr=(r->status->hw_ptr+delta)%r->boundary;
  if(stop_threshold_enabled && s->stream==SNDRV_PCM_STREAM_PLAYBACK && snd_pcm_playback_hw_avail(r)==0)
   snd_pcm_stop(s,SNDRV_PCM_STATE_XRUN);
 }
}
static void snd_pcm_period_elapsed(struct snd_pcm_substream *s) {
 stream_lock(s);snd_pcm_period_elapsed_under_stream_lock(s);stream_unlock(s);
}
static int snd_pcm_lib_ioctl(struct snd_pcm_substream *s,unsigned int cmd,void *arg) {
 (void)arg;assert(!lock_depth);if(cmd!=SNDRV_PCM_IOCTL1_RESET)return -ENXIO;
 stream_lock(s);
 if(snd_pcm_running(s)){s->runtime->status->hw_ptr%=s->runtime->buffer_size;}
 else {s->runtime->status->hw_ptr=0;}
 stream_unlock(s);return 0;
}
'''
fixture=r'''
static struct q6apm_graph graph;
static struct q6apm_dai_rtd prtd;
static struct fake_control control;
static struct fake_status status;
static struct snd_pcm_runtime runtime;
static struct snd_pcm_substream substream;
static struct device device;
static struct q6apm_dai_data pdata;
static struct snd_soc_component component;
static void reset_fixture(void) {
 assert(!lock_depth);memset(&graph,0,sizeof graph);memset(&prtd,0,sizeof prtd);
 control.appl_ptr=status.hw_ptr=0;period_events=xruns=0;stop_threshold_enabled=false;
 runtime=(struct snd_pcm_runtime){.private_data=&prtd,.control=&control,.status=&status,
  .period_size=480,.buffer_size=960,.boundary=983040,.periods=2,.rate=48000,.channels=2,.state=SNDRV_PCM_STATE_SETUP};
 substream=(struct snd_pcm_substream){.runtime=&runtime,.stream=SNDRV_PCM_STREAM_PLAYBACK};
 prtd=(struct q6apm_dai_rtd){.substream=&substream,.graph=&graph,.dev=&device,.pcm_size=3840,.periods=2,.bits_per_sample=16};
 component=(struct snd_soc_component){.dev=&device,.pdata=&pdata};pointer_component=&component;
}
'''
tests=r'''
static unsigned int groups;
static void prepare(void) {
 assert(q6apm_dai_prepare(&component,&substream)==0);
 assert(prtd.queue_ptr==0 && prtd.in_flight==0);
 assert(q6apm_dai_ioctl(&component,&substream,SNDRV_PCM_IOCTL1_RESET,NULL)==0);
 control.appl_ptr=status.hw_ptr;runtime.state=SNDRV_PCM_STATE_PREPARED;
}
static void ack(void) {stream_lock(&substream);assert(q6apm_dai_ack(&component,&substream)==0);stream_unlock(&substream);}
static void trigger(int cmd) {stream_lock(&substream);assert(q6apm_dai_trigger(&component,&substream,cmd)==0);stream_unlock(&substream);}
static void start_full(void) {unsigned int before=graph.sends;control.appl_ptr=960;ack();assert(graph.sends==before);trigger(SNDRV_PCM_TRIGGER_START);runtime.state=SNDRV_PCM_STATE_RUNNING;assert(graph.sends==before+2 && prtd.in_flight==2);}
static void complete(void) {
 assert(graph.head<graph.tail);unsigned int slot=graph.fifo[graph.head++];assert(graph.held[slot]);graph.held[slot]=false;
 graph.rx_data.hw_ptr=slot+1;
 event_handler(APM_CLIENT_EVENT_DATA_WRITE_DONE,0,NULL,&prtd);
}
static void stop(void) {trigger(SNDRV_PCM_TRIGGER_STOP);runtime.state=SNDRV_PCM_STATE_SETUP;}
int main(void) {
 reset_fixture();prepare();assert(prtd.state==Q6APM_STREAM_READY && !graph.sends);groups++;
 start_full();assert(!graph.overwrites);groups++;
 unsigned int sends=graph.sends;stop();control.appl_ptr=25440000;ack();assert(graph.sends==sends);groups++;
 prepare();assert(graph.stops==1 && graph.frees==1 && prtd.queue_ptr==0);start_full();groups++;

 reset_fixture();prepare();control.appl_ptr=960;runtime.state=SNDRV_PCM_STATE_SETUP;ack();assert(!graph.sends);groups++;
 reset_fixture();prepare();start_full();control.appl_ptr=1440;ack();assert(graph.sends==2);
 complete();assert(graph.sends==3 && prtd.in_flight==2 && !graph.overwrites);groups++;
 reset_fixture();prepare();start_full();
 for(int i=0;i<30;i++){complete();control.appl_ptr=(control.appl_ptr+480)%runtime.boundary;ack();assert(prtd.in_flight==2 && !graph.overwrites);}
 groups++;

 reset_fixture();prepare();runtime.state=SNDRV_PCM_STATE_RUNNING;prtd.state=Q6APM_STREAM_RUNNING;
 status.hw_ptr=prtd.queue_ptr=runtime.boundary-480;control.appl_ptr=480;graph.index=1;ack();
 assert(graph.sends==2 && prtd.queue_ptr==480 && prtd.in_flight==2 && !graph.overwrites);groups++;
 reset_fixture();prepare();start_full();sends=graph.sends;
 assert(q6apm_dai_ioctl(&component,&substream,SNDRV_PCM_IOCTL1_RESET,NULL)==0);
 control.appl_ptr=status.hw_ptr;control.appl_ptr+=960;ack();assert(graph.sends==sends);complete();
 assert(!graph.overwrites);groups++;
 reset_fixture();prepare();control.appl_ptr=480;ack();
 assert(q6apm_dai_ioctl(&component,&substream,SNDRV_PCM_IOCTL1_RESET,NULL)==0);control.appl_ptr=status.hw_ptr;
 start_full();assert(!graph.overwrites);groups++;

 reset_fixture();prepare();start_full();trigger(SNDRV_PCM_TRIGGER_SUSPEND);runtime.state=SNDRV_PCM_STATE_SUSPENDED;
 sends=graph.sends;control.appl_ptr+=480;ack();assert(graph.sends==sends);groups++;
 stream_lock(&substream);assert(q6apm_dai_trigger(&component,&substream,SNDRV_PCM_TRIGGER_RESUME)==-ENOSYS);stream_unlock(&substream);groups++;
 prepare();start_full();assert(prtd.in_flight==2 && !graph.overwrites);groups++;
 reset_fixture();prepare();graph.fail_send=1;control.appl_ptr=960;
 stream_lock(&substream);assert(q6apm_dai_trigger(&component,&substream,SNDRV_PCM_TRIGGER_START)==-EBUSY);stream_unlock(&substream);
 assert(xruns==1 && runtime.state==SNDRV_PCM_STATE_XRUN && prtd.state==Q6APM_STREAM_STOPPED);
 sends=graph.sends;ack();assert(graph.sends==sends);graph.fail_send=0;prepare();control.appl_ptr=960;trigger(SNDRV_PCM_TRIGGER_START);
 assert(prtd.in_flight==2 && !graph.overwrites);groups++;

 reset_fixture();prepare();start_full();stop();graph.stop_error=-ETIMEDOUT;unsigned int frees=graph.frees,allocs=graph.allocs;
 assert(q6apm_dai_prepare(&component,&substream)==-ETIMEDOUT);assert(graph.frees==frees && graph.allocs==allocs);
 assert(prtd.graph_faulted);graph.stop_error=0;
 assert(q6apm_dai_prepare(&component,&substream)==-EIO);assert(graph.frees==frees);groups++;
 reset_fixture();graph.alloc_error=-ENOMEM;assert(q6apm_dai_prepare(&component,&substream)==-ENOMEM);assert(prtd.state!=Q6APM_STREAM_RUNNING);groups++;
 reset_fixture();graph.format_error=-EINVAL;assert(q6apm_dai_prepare(&component,&substream)==-EINVAL);assert(prtd.state!=Q6APM_STREAM_RUNNING);groups++;
 reset_fixture();graph.start_error=-EIO;assert(q6apm_dai_prepare(&component,&substream)==-EIO);assert(prtd.state!=Q6APM_STREAM_RUNNING);groups++;
 reset_fixture();prepare();period_events=0;event_handler(APM_CLIENT_EVENT_DATA_WRITE_DONE,0,NULL,&prtd);
 assert(!period_events && !graph.sends && !prtd.in_flight);groups++;
 reset_fixture();prepare();runtime.state=SNDRV_PCM_STATE_RUNNING;prtd.state=Q6APM_STREAM_RUNNING;prtd.in_flight=3;
 stream_lock(&substream);assert(q6apm_dai_ack(&component,&substream)==-EPIPE);stream_unlock(&substream);assert(xruns==1 && !graph.sends);groups++;

 reset_fixture();substream.rtd.voice=true;runtime.private_data=NULL;
 assert(q6apm_dai_ack(&component,&substream)==0);assert(q6apm_dai_prepare(&component,&substream)==0);
 assert(q6apm_dai_trigger(&component,&substream,SNDRV_PCM_TRIGGER_START)==0);
 assert(q6apm_dai_ioctl(&component,&substream,SNDRV_PCM_IOCTL1_RESET,NULL)==0);assert(!graph.sends);groups++;
 reset_fixture();substream.stream=SNDRV_PCM_STREAM_CAPTURE;prepare();assert(graph.reads==2);
 trigger(SNDRV_PCM_TRIGGER_SUSPEND);runtime.state=SNDRV_PCM_STATE_SUSPENDED;
 unsigned int reads=graph.reads;event_handler(APM_CLIENT_EVENT_DATA_READ_DONE,0,NULL,&prtd);assert(graph.reads==reads);groups++;
 reset_fixture();substream.stream=SNDRV_PCM_STREAM_CAPTURE;prepare();trigger(SNDRV_PCM_TRIGGER_START);runtime.state=SNDRV_PCM_STATE_RUNNING;
 graph.read_error=-EBUSY;event_handler(APM_CLIENT_EVENT_DATA_READ_DONE,0,NULL,&prtd);
 assert(prtd.state==Q6APM_STREAM_STOPPED && runtime.state==SNDRV_PCM_STATE_XRUN);groups++;
 reset_fixture();graph.start_error=-ETIMEDOUT;assert(q6apm_dai_prepare(&component,&substream)==-ETIMEDOUT);
 assert(prtd.graph_faulted);graph.start_error=0;assert(q6apm_dai_prepare(&component,&substream)==-EIO);groups++;
 for(int cycle=0;cycle<100;cycle++){
  reset_fixture();prepare();start_full();trigger(SNDRV_PCM_TRIGGER_SUSPEND);runtime.state=SNDRV_PCM_STATE_SUSPENDED;
  prepare();start_full();assert(!graph.overwrites && prtd.in_flight==2);stop();
  sends=graph.sends;control.appl_ptr+=960;ack();assert(graph.sends==sends);
 }
 groups++;
 reset_fixture();prepare();
 prtd.position_valid=true;
 for(unsigned int periods=2;periods<=8;periods++) {
  runtime.periods=periods;runtime.buffer_size=periods*runtime.period_size;
  for(unsigned int n=0;n<=periods;n++) {
   graph.rx_data.hw_ptr=n;
   assert(q6apm_dai_pointer(&component,&substream)==(n%periods)*runtime.period_size);
  }
 }
 groups++;
 reset_fixture();prepare();start_full();stop_threshold_enabled=true;
 complete();assert(status.hw_ptr==480 && !xruns);complete();
 assert(status.hw_ptr==960 && xruns==1 && runtime.state==SNDRV_PCM_STATE_XRUN);groups++;
 for(unsigned int periods=2;periods<=8;periods++) {
  reset_fixture();runtime.periods=prtd.periods=periods;
  runtime.buffer_size=periods*runtime.period_size;prtd.pcm_size=runtime.buffer_size*4;
  prepare();control.appl_ptr=runtime.buffer_size;ack();trigger(SNDRV_PCM_TRIGGER_START);
  runtime.state=SNDRV_PCM_STATE_RUNNING;stop_threshold_enabled=true;
  assert(prtd.in_flight==periods);
  for(unsigned int n=1;n<=periods;n++) {
   complete();assert(status.hw_ptr==n*runtime.period_size);
   assert(xruns==(n==periods) && prtd.in_flight==periods-n);
  }
  assert(runtime.state==SNDRV_PCM_STATE_XRUN && !graph.overwrites);
 }
 groups++;
 reset_fixture();prepare();start_full();complete();assert(prtd.position_valid);
 stop();assert(!prtd.position_valid);graph.rx_data.hw_ptr=1;
 prepare();assert(graph.rx_data.hw_ptr==1 && !prtd.position_valid && q6apm_dai_pointer(&component,&substream)==0);
 start_full();assert(q6apm_dai_pointer(&component,&substream)==0);
 complete();assert(prtd.position_valid && q6apm_dai_pointer(&component,&substream)==480);groups++;
 reset_fixture();substream.stream=SNDRV_PCM_STREAM_CAPTURE;graph.tx_data.hw_ptr=1;
 prepare();assert(graph.tx_data.hw_ptr==1 && !prtd.position_valid && q6apm_dai_pointer(&component,&substream)==0);
 graph.tx_data.hw_ptr=1;event_handler(APM_CLIENT_EVENT_DATA_READ_DONE,0,NULL,&prtd);
 assert(prtd.position_valid && q6apm_dai_pointer(&component,&substream)==480);groups++;
 reset_fixture();prepare();start_full();complete();stop();complete();
 assert(!prtd.position_valid && q6apm_dai_pointer(&component,&substream)==0);
 event_handler(APM_CLIENT_EVENT_DATA_WRITE_DONE,0,NULL,&prtd);
 assert(!prtd.position_valid && prtd.in_flight==0);groups++;
 reset_fixture();prepare();graph.rx_data.hw_ptr=1;
 event_handler(APM_CLIENT_EVENT_DATA_WRITE_DONE,0,NULL,&prtd);
 assert(!prtd.position_valid && q6apm_dai_pointer(&component,&substream)==0);groups++;
 reset_fixture();substream.stream=SNDRV_PCM_STREAM_CAPTURE;prepare();
 trigger(SNDRV_PCM_TRIGGER_SUSPEND);runtime.state=SNDRV_PCM_STATE_SUSPENDED;
 graph.tx_data.hw_ptr=1;event_handler(APM_CLIENT_EVENT_DATA_READ_DONE,0,NULL,&prtd);
 assert(!prtd.position_valid && q6apm_dai_pointer(&component,&substream)==0);groups++;
 reset_fixture();graph.push_pull=true;
 struct sh_mem_pull_push_mode_position_buffer pos={5,200};prtd.pos_buffer=&pos;
 assert(q6apm_dai_pointer(&component,&substream)==50);groups++;
 assert(!lock_depth);
 printf("pcm_lifecycle_test=ready|groups=%u|suspend_cycles=100|stop_ack=blocked|pre_start_ack=blocked|boundary_wrap=passed|dma_credit=bounded|send_failure=xrun|native_voice=unchanged|real_pointer=covered|tail_xrun=detected|stale_counter=ignored|fresh_position_gate=covered|sound_devices=0\n",groups);
}
'''
oldtest=r'''
int main(void) {
 reset_fixture();graph.running=graph.allocated=true;graph.periods=2;
 prtd.state=Q6APM_STREAM_RUNNING;prtd.pcm_count=1920;
 control.appl_ptr=25440000;prtd.queue_ptr=25440000;
 stream_lock(&substream);assert(q6apm_dai_trigger(&component,&substream,SNDRV_PCM_TRIGGER_STOP)==0);
 assert(q6apm_dai_ack(&component,&substream)==0);stream_unlock(&substream);
 assert(graph.sends==53000 && graph.overwrites>0);
 printf("baseline_pcm_defect=reproduced|post_stop_writes=%u|ring_periods=2|sound_devices=0\n",graph.sends);
}
'''
with tempfile.TemporaryDirectory(prefix='q6apm-lifecycle-test-') as d:
    root=Path(d)
    names=['q6apm_dai_align_queue','q6apm_dai_queue_playback','event_handler',
           'q6apm_dai_pointer','q6apm_dai_prepare','q6apm_dai_ack','q6apm_dai_ioctl','q6apm_dai_trigger']
    new=prelude+'\nstatic int q6apm_dai_queue_playback(struct snd_pcm_substream *s);\n'
    new+='\n'.join(function(source,n) for n in names)+fixture+tests
    old=prelude+'\n'.join(function(baseline,n) for n in ['q6apm_dai_pointer','q6apm_dai_ack','q6apm_dai_trigger'])+fixture+oldtest
    jobs=[('baseline',old)]
    if a.previous:
        previous=a.previous.read_text()
        prior=prelude+'\nstatic int q6apm_dai_queue_playback(struct snd_pcm_substream *s);\n'
        prior+='\n'.join(function(previous,n) for n in names)+fixture+tests[:tests.index('int main(void)')]+r'''int main(void) {
 (void)groups;
 reset_fixture();prepare();start_full();stop_threshold_enabled=true;
 complete();complete();
 assert(status.hw_ptr==959 && control.appl_ptr==960 && !xruns && runtime.state==SNDRV_PCM_STATE_RUNNING);
 assert(prtd.in_flight==0 && graph.head==graph.tail);
 reset_fixture();prepare();graph.rx_data.hw_ptr=1;prepare();
 assert(q6apm_dai_pointer(&component,&substream)==479);
 puts("release2_pointer_defect=reproduced|drained_hw=959|appl=960|missing_frame=1|false_running=yes|stale_prepare_position=479|sound_devices=0");
}
'''
        jobs.append(('release2-pointer-negative',prior))
    jobs.append(('candidate',new))
    for name,body in jobs:
        f=root/(name+'.c');f.write_text(body);exe=root/name
        cmd=[a.cc,'-std=gnu11','-O1','-g','-Wall','-Wextra','-Werror','-Wno-unused-function',
             '-Wno-unused-parameter','-fsanitize=address,undefined',str(f),'-o',str(exe)]
        subprocess.run(cmd,check=True);subprocess.run([str(exe)],check=True)
