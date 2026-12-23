#!/usr/bin/env python3
"""Compile real ASoC, Q6 PCM and AW startup functions in a silent fixture.

This checks call ordering and error propagation, not acoustic quality. Hardware
status, I2C and DSP transport are external dependencies represented by fixtures.
The previous lifecycle fixtures supply their existing, separately tested mocks;
no Python module is imported/executed to obtain those literal definitions.
"""
import argparse
import ast
from pathlib import Path
import re
import subprocess
import tempfile


def literal(path, name):
    for node in ast.parse(path.read_text()).body:
        if isinstance(node, ast.Assign):
            if any(isinstance(t, ast.Name) and t.id == name for t in node.targets):
                return ast.literal_eval(node.value)
    raise AssertionError((path, name))


def function(source, name):
    match = re.search(r'^(?:static )?(?:[\w*]+\s+)+\b' + re.escape(name) +
                      r'\([^;]+?\n\{', source, re.M)
    assert match, name
    return source[match.start():source.index('\n}', match.start()) + 2]


p = argparse.ArgumentParser(description=__doc__)
p.add_argument('candidate', type=Path, help='AW C/header/lifecycle and machine C')
p.add_argument('pcm', type=Path, help='unchanged release3 Q6 PCM source')
p.add_argument('soc_pcm', type=Path, help='prepared kernel sound/soc/soc-pcm.c')
p.add_argument('soc_dai', type=Path, help='prepared kernel sound/soc/soc-dai.c')
p.add_argument('backend', type=Path, help='prepared Q6 LPASS backend source')
p.add_argument('--cc', default='cc')
a = p.parse_args()
here = Path(__file__).resolve().parent
lifecycle = here.parent / 'lifecycle'
aw_validator = lifecycle / 'validate-amplifier-lifecycle.py'
pcm_validator = lifecycle / 'validate-pcm-lifecycle.py'
aw_source = (a.candidate / 'aw88261.c').read_text()
aw_header = (a.candidate / 'aw88261.h').read_text().split('struct aw88261 {', 1)[0] + '\n#endif\n'
aw_lifecycle = (a.candidate / 'aw88263s-lifecycle.h').read_text()
machine = (a.candidate / 'sc8280xp.c').read_text()
pcm = a.pcm.read_text()
soc_pcm, soc_dai = a.soc_pcm.read_text(), a.soc_dai.read_text()

api = r'''
extern int amp_all_ready(void);
extern void trace_event(int);
extern void amp_reset(void);
extern void amp_prepare(void);
extern void amp_clock_start(void);
extern void amp_flush(void);
extern int amp_command(int,int,int,int,int,int);
extern void amp_fault(int,int);
extern int amp_safe(void);
extern int amp_pending(void);
extern void amp_scope_tests(void);
extern void pcm_reset(void);
extern int pcm_command(int);
extern unsigned int pcm_sends(void);
extern unsigned int pcm_early(void);
'''

amp_types = r'''
#define SNDRV_PCM_STREAM_PLAYBACK 0
#define SNDRV_PCM_STREAM_CAPTURE 1
#define SND_SOC_DPCM_UPDATE_FE 2
static bool marble_board=true;
struct snd_soc_dai_link {int id;bool dynamic,no_pcm;};
struct snd_soc_pcm_runtime {struct snd_soc_dai_link *dai_link;struct snd_soc_dpcm *client;struct snd_pcm_substream *stream;struct {int runtime_update;} dpcm[2];};
struct snd_soc_dpcm {struct snd_soc_pcm_runtime *fe;struct snd_soc_dpcm *next;};
struct snd_pcm {bool nonatomic;};
struct snd_pcm_substream {int stream;struct snd_pcm *pcm;struct snd_soc_pcm_runtime *rtd;void *runtime;};
struct snd_soc_component {struct aw88261 *data;};
struct snd_soc_dai {struct snd_soc_component *component;};
static struct snd_soc_pcm_runtime *snd_soc_substream_to_rtd(struct snd_pcm_substream *s) {return s->rtd;}
static struct snd_pcm_substream *snd_soc_dpcm_get_substream(struct snd_soc_pcm_runtime *r,int stream) {(void)stream;return r->stream;}
static struct aw88261 *snd_soc_component_get_drvdata(struct snd_soc_component *c) {return c->data;}
#define for_each_dpcm_fe(be,stream,d) for((d)=(be)->client;(d);(d)=(d)->next)
'''
amp_fixture = r'''
static struct regmap buses[2];
static struct aw_device devices[2];
static struct aw88261 codecs[2];
static const char *profile_names[]={"Music","Receiver"};
static struct aw_prof_desc profiles[]={{0},{1}};
static bool clocks,clock_absent;
static unsigned long clock_time;
static unsigned int ready_delay[2]={4,18};
static void fixture_status(struct regmap *m) {
 int i=m==&buses[1];
 m->words[1]=clocks && !clock_absent && jiffies>=clock_time+ready_delay[i]?0x311:0;
}
void amp_reset(void) {
 assert(!lock_depth);memset(buses,0,sizeof buses);memset(devices,0,sizeof devices);memset(codecs,0,sizeof codecs);
 clocks=clock_absent=false;clock_time=jiffies=0;atomic_context=false;marble_board=true;
 firmware_loads=unmute_writes=bus_writes=0;firmware_error=cancel_hook=0;
 for(int i=0;i<2;i++) {
  buses[i].fail_read=buses[i].fail_write=-1;
  buses[i].words[0]=AW88263S_CHIP_ID;buses[i].words[4]=0xb443;buses[i].words[5]=0xf039;
  devices[i].regmap=&buses[i];devices[i].chip_id=AW88263S_CHIP_ID;devices[i].fw_status=AW88261_DEV_FW_OK;
  devices[i].volume_desc=(struct aw_volume_desc){60,0,720};
  devices[i].prof_info=(struct aw_prof_info){2,profile_names,profiles};
  codecs[i].aw_pa=&devices[i];codecs[i].regmap=&buses[i];
  codecs[i].stream_muted=true;codecs[i].profile_dirty=true;codecs[i].phase_sync=true;
 }
}
void amp_prepare(void) {
 for(int i=0;i<2;i++) {
  current_codec=&codecs[i];
  assert(aw88263s_playback_event(&codecs[i],SND_SOC_DAPM_PRE_PMU)==0);
  assert(aw88263s_mute_stream(&codecs[i],false)==0);
 }
}
void amp_clock_start(void) {clocks=true;clock_time=jiffies;trace_event(50);}
int amp_all_ready(void) {
 return codecs[0].power_state==AW88263S_RUNNING && codecs[1].power_state==AW88263S_RUNNING;
}
int amp_pending(void) {return codecs[0].start_work.pending+codecs[1].start_work.pending;}
int amp_safe(void) {
 for(int i=0;i<2;i++)if(!(buses[i].words[5]&0x10) && !(buses[i].words[4]&3))return 0;
 return 1;
}
void amp_fault(int which,int kind) {
 if(kind==1)clock_absent=true;
 if(kind==2)buses[which].fail_read=1;
 if(kind==3)buses[which].fail_write=5;
}
int amp_command(int i,int cmd,int synchronous,int feid,int nonatomic,int board) {
 struct snd_soc_dai_link link={.id=feid,.dynamic=true};
 struct snd_pcm_substream fe_stream={.runtime=&link};
 struct snd_soc_pcm_runtime fe={.dai_link=&link,.stream=&fe_stream,.dpcm={{SND_SOC_DPCM_UPDATE_FE}}};
 struct snd_soc_dpcm connection={.fe=&fe};
 struct snd_soc_pcm_runtime be={.client=&connection};
 struct snd_pcm pcm={.nonatomic=nonatomic};
 struct snd_pcm_substream stream={.stream=SNDRV_PCM_STREAM_PLAYBACK,.pcm=&pcm,.rtd=&be,.runtime=&link};
 struct snd_soc_component component={.data=&codecs[i]};
 struct snd_soc_dai dai={.component=&component};
 current_codec=&codecs[i];marble_board=board;
 int ret=synchronous?aw88261_trigger(&stream,cmd,&dai):aw88263s_trigger(&codecs[i],cmd);
 if(cmd==SNDRV_PCM_TRIGGER_START && codecs[i].power_state==AW88263S_RUNNING)trace_event(100+i);
 if(cmd==SNDRV_PCM_TRIGGER_STOP)trace_event(400+i);
 return ret;
}
void amp_flush(void) {
 for(int n=0;n<200 && amp_pending();n++) {
  for(int i=0;i<2;i++)if(codecs[i].start_work.pending) {
   current_codec=&codecs[i];
   if(jiffies<codecs[i].start_work.due)jiffies=codecs[i].start_work.due;
   codecs[i].start_work.pending=false;aw88263s_start_work(&codecs[i]);
  }
 }
 assert(!amp_pending());
}
void amp_scope_tests(void) {
 struct snd_soc_dai_link media_link={.id=0,.dynamic=true},voice_link={.id=3,.dynamic=true};
 struct snd_pcm_substream media={.runtime=&media_link},voice={.runtime=&voice_link};
 struct snd_soc_pcm_runtime media_fe={.dai_link=&media_link,.stream=&media,.dpcm={{SND_SOC_DPCM_UPDATE_FE}}};
 struct snd_soc_pcm_runtime voice_fe={.dai_link=&voice_link,.stream=&voice};
 struct snd_soc_dpcm voice_dpcm={.fe=&voice_fe},media_dpcm={.fe=&media_fe,.next=&voice_dpcm};
 struct snd_soc_pcm_runtime be={.client=&media_dpcm};
 struct snd_pcm_substream backend={.rtd=&be,.runtime=media.runtime};
 marble_board=true;
 assert(aw88263s_sync_media_start(&backend));
 media_fe.dpcm[0].runtime_update=0;assert(!aw88263s_sync_media_start(&backend));
 media_fe.dpcm[0].runtime_update=SND_SOC_DPCM_UPDATE_FE;
 backend.runtime=voice.runtime;assert(!aw88263s_sync_media_start(&backend));
 backend.runtime=media.runtime;backend.stream=SNDRV_PCM_STREAM_CAPTURE;
 assert(!aw88263s_sync_media_start(&backend));
 backend.stream=SNDRV_PCM_STREAM_PLAYBACK;media_link.no_pcm=true;
 assert(!aw88263s_sync_media_start(&backend));media_link.no_pcm=false;media_link.dynamic=false;
 assert(!aw88263s_sync_media_start(&backend));media_link.dynamic=true;
 media_fe.stream=NULL;assert(!aw88263s_sync_media_start(&backend));
}
'''
amp_prelude = literal(aw_validator, 'prelude').replace(
    'return !strcmp(n,"xiaomi,marble");', 'return marble_board && !strcmp(n,"xiaomi,marble");')
# The compatibility mock's state must be declared before its function.
amp_prelude = amp_prelude.replace('static bool of_machine_is_compatible',
                                'static bool marble_board=true;\nstatic bool of_machine_is_compatible')
amp_types = amp_types.replace('static bool marble_board=true;\n', '')
amp_state = literal(aw_validator, 'state').replace(
    'static int regmap_read(', 'static void fixture_status(struct regmap *);\nstatic int regmap_read(').replace(
    '*v=m->words[r];return 0;', 'if(r==1){fixture_status(m);}\n    *v=m->words[r];return 0;')
aw_functions = ['aw88261_marble_attenuation', 'aw88261_dev_set_volume',
                'aw88261_dev_i2s_tx_enable', 'aw88261_dev_pwd',
                'aw88261_dev_amppd', 'aw88261_dev_mute']
amp_c = (api + amp_prelude + aw_header + amp_state + '\n'.join(function(aw_source, n) for n in aw_functions) +
         aw_lifecycle + amp_types + function(aw_source, 'aw88263s_sync_media_start') +
         function(aw_source, 'aw88261_trigger') + amp_fixture)

pcm_prelude = literal(pcm_validator, 'prelude')
pcm_prelude = pcm_prelude.replace('static int q6apm_write_async(',
                                'static unsigned int early_sends;\nstatic int q6apm_write_async(')
pcm_prelude = pcm_prelude.replace('unsigned int slot=g->index;',
                                'if(!amp_all_ready()){early_sends++;}\n trace_event(200);\n unsigned int slot=g->index;')
pcm_names = ['q6apm_dai_align_queue', 'q6apm_dai_queue_playback', 'event_handler',
             'q6apm_dai_pointer', 'q6apm_dai_prepare', 'q6apm_dai_ack',
             'q6apm_dai_ioctl', 'q6apm_dai_trigger']
pcm_c = (api + pcm_prelude + '\nstatic int q6apm_dai_queue_playback(struct snd_pcm_substream *s);\n' +
         '\n'.join(function(pcm, n) for n in pcm_names) + literal(pcm_validator, 'fixture') + r'''
void pcm_reset(void) {
 reset_fixture();early_sends=0;
 assert(q6apm_dai_prepare(&component,&substream)==0);
 assert(q6apm_dai_ioctl(&component,&substream,SNDRV_PCM_IOCTL1_RESET,NULL)==0);
 runtime.state=SNDRV_PCM_STATE_PREPARED;control.appl_ptr=runtime.buffer_size;
 stream_lock(&substream);assert(q6apm_dai_ack(&component,&substream)==0);stream_unlock(&substream);
 assert(!graph.sends);
}
int pcm_command(int cmd) {
 if(cmd==SNDRV_PCM_TRIGGER_STOP)trace_event(300);
 stream_lock(&substream);int ret=q6apm_dai_trigger(&component,&substream,cmd);stream_unlock(&substream);
 return ret;
}
unsigned int pcm_sends(void) {return graph.sends;}
unsigned int pcm_early(void) {return early_sends;}
''')

asoc_prelude = r'''
#include <assert.h>
#include <stdbool.h>
#include <stdio.h>
#include <string.h>
#include <errno.h>
#define SNDRV_PCM_STREAM_PLAYBACK 0
#define SNDRV_PCM_STREAM_CAPTURE 1
#define SNDRV_PCM_TRIGGER_START 1
#define SNDRV_PCM_TRIGGER_STOP 0
#define SNDRV_PCM_TRIGGER_RESUME 6
#define SNDRV_PCM_TRIGGER_SUSPEND 7
#define SNDRV_PCM_TRIGGER_PAUSE_PUSH 3
#define SNDRV_PCM_TRIGGER_PAUSE_RELEASE 4
#define SNDRV_PCM_TRIGGER_DRAIN 8
#define SND_SOC_DPCM_UPDATE_NO 0
#define SND_SOC_DPCM_UPDATE_FE 2
#define SND_SOC_DPCM_STATE_START 4
#define SND_SOC_DPCM_STATE_STOP 5
#define SND_SOC_DPCM_STATE_PAUSED 6
#define SND_SOC_TRIGGER_ORDER_DEFAULT 0
#define SND_SOC_TRIGGER_ORDER_LDC 1
#define SND_SOC_TRIGGER_ORDER_MAX 2
enum snd_soc_dpcm_trigger {SND_SOC_DPCM_TRIGGER_PRE,SND_SOC_DPCM_TRIGGER_POST};
#define dev_err(...) ((void)0)
#define dev_dbg(...) ((void)0)
#define snd_soc_ret(dev,ret,...) (ret)
struct snd_pcm_substream;
struct snd_soc_dai;
struct snd_soc_dai_link {
 int id;bool dynamic,no_pcm;const char *name;enum snd_soc_dpcm_trigger trigger[2];int trigger_start,trigger_stop;
};
struct snd_soc_component_driver {int trigger_start,trigger_stop;};
struct snd_soc_component {struct snd_soc_component_driver *driver;};
struct snd_soc_dai_ops {int (*trigger)(struct snd_pcm_substream *,int,struct snd_soc_dai *);};
struct snd_soc_dai_driver {struct snd_soc_dai_ops *ops;};
struct snd_soc_dai {struct snd_soc_dai_driver *driver;int index,id;void *dev;bool marked;};
struct snd_soc_pcm_runtime {
 void *dev;struct snd_soc_dai_link *dai_link;struct {int runtime_update,state;} dpcm[2];
 struct snd_soc_dai *dais[3];int ndais;struct snd_soc_component *component;
};
struct snd_pcm_substream {int stream;struct snd_soc_pcm_runtime *rtd;};
struct snd_soc_card {struct snd_soc_dai_link *links;int nlinks;};
#define for_each_card_prelinks(c,i,l) for((i)=0;(i)<(c)->nlinks && ((l)=&(c)->links[i]);(i)++)
#define for_each_rtd_dais(r,i,d) for((i)=0;(i)<(r)->ndais && ((d)=(r)->dais[i]);(i)++)
#define for_each_rtd_components(r,i,c) for((i)=0;(i)<1 && ((c)=(r)->component);(i)++)
#define soc_dai_mark_push(d,s,m) ((d)->marked=true)
#define soc_dai_mark_match(d,s,m) ((d)->marked)
#define soc_dai_mark_pop(d,m) ((d)->marked=false)
static struct snd_soc_pcm_runtime *snd_soc_substream_to_rtd(struct snd_pcm_substream *s) {return s->rtd;}
static int soc_dai_ret(struct snd_soc_dai *d,int r) {(void)d;return r;}
static bool snd_soc_dai_stream_valid(struct snd_soc_dai *d,int s) {(void)d;(void)s;return true;}
static bool snd_soc_dai_mute_is_ctrled_at_trigger(struct snd_soc_dai *d) {(void)d;return false;}
static void snd_soc_dai_digital_mute(struct snd_soc_dai *d,int mute,int stream) {(void)d;(void)mute;(void)stream;assert(0);}
static struct snd_pcm_substream fe_stream,be_stream;
static bool synchronous=true;
static int fe_id,nonatomic=1,board=1,backend_error;
static int events[2000],event_count;
void trace_event(int event) {assert(event_count<2000);events[event_count++]=event;}
static int event_pos(int event) {for(int i=0;i<event_count;i++)if(events[i]==event)return i;return -1;}
static int snd_soc_link_trigger(struct snd_pcm_substream *s,int cmd,int rollback) {(void)s;(void)cmd;(void)rollback;return 0;}
static int snd_soc_pcm_component_trigger(struct snd_pcm_substream *s,int cmd,int rollback) {
 (void)rollback;return s==&fe_stream?pcm_command(cmd):0;
}
struct q6apm_graph {int error;};
struct q6apm_lpass_dai_data {struct q6apm_graph *graph[1];bool is_port_started[1],voice_bridge[1];};
static struct q6apm_graph backend_graph;
static struct q6apm_lpass_dai_data backend_data;
static struct q6apm_lpass_dai_data *dev_get_drvdata(void *dev) {(void)dev;return &backend_data;}
static int q6apm_graph_start(struct q6apm_graph *g) {if(g->error)return g->error;amp_clock_start();return 0;}
BACKEND_FUNCTION
static int backend_dai_trigger(struct snd_pcm_substream *s,int cmd,struct snd_soc_dai *d) {
 if(d->index==0)return q6apm_lpass_dai_trigger(s,cmd,d);
 return amp_command(d->index-1,cmd,synchronous,fe_id,nonatomic,board);
}
static int soc_pcm_trigger(struct snd_pcm_substream *,int);
/* BE reference counting is outside this startup-contract fixture. */
static int dpcm_be_dai_trigger(struct snd_soc_pcm_runtime *fe,int stream,int cmd) {
 (void)fe;(void)stream;return soc_pcm_trigger(&be_stream,cmd);
}
'''
table_start = soc_pcm.index('#define TRIGGER_MAX 3')
table_end = soc_pcm.index('\nstatic int soc_pcm_trigger(', table_start)
asoc_prelude = asoc_prelude.replace('BACKEND_FUNCTION', function(a.backend.read_text(), 'q6apm_lpass_dai_trigger'))
asoc_functions = '\n'.join(function(soc_dai, n) for n in ['soc_dai_trigger', 'snd_soc_pcm_dai_trigger'])
asoc_functions += '\n' + soc_pcm[table_start:table_end]
asoc_functions += '\n'.join(function(soc_pcm, n) for n in ['soc_pcm_trigger', 'dpcm_dai_trigger_fe_be', 'dpcm_fe_dai_do_trigger'])
asoc_functions += function(machine, 'marble_media_trigger_order')
asoc_tests = r'''
static struct snd_soc_dai_ops ops={.trigger=backend_dai_trigger};
static struct snd_soc_dai_driver dai_driver={.ops=&ops};
static struct snd_soc_component_driver component_driver;
static struct snd_soc_component component={.driver=&component_driver};
static struct snd_soc_dai dais[3];
static struct snd_soc_dai_link links[7];
static struct snd_soc_pcm_runtime fe,be;
static unsigned int groups;
static void reset(int post,int sync) {
 memset(links,0,sizeof links);memset(&fe,0,sizeof fe);memset(&be,0,sizeof be);
 for(int i=0;i<7;i++)links[i]=(struct snd_soc_dai_link){.id=i,.dynamic=true,.name="fixture"};
 links[6].no_pcm=true;
 if(post) {struct snd_soc_card card={links,7};marble_media_trigger_order(&card);}
 fe.dai_link=&links[0];be.dai_link=&links[6];fe.component=be.component=&component;
 be.ndais=3;
 for(int i=0;i<3;i++) {dais[i]=(struct snd_soc_dai){.driver=&dai_driver,.index=i};be.dais[i]=&dais[i];}
 fe_stream=(struct snd_pcm_substream){.stream=0,.rtd=&fe};
 be_stream=(struct snd_pcm_substream){.stream=0,.rtd=&be};
 synchronous=sync;fe_id=0;nonatomic=board=1;backend_error=event_count=0;
 backend_graph=(struct q6apm_graph){0};backend_data=(struct q6apm_lpass_dai_data){.graph={&backend_graph}};
 amp_reset();amp_prepare();pcm_reset();
}
static int start(void) {backend_graph.error=backend_error;return dpcm_fe_dai_do_trigger(&fe_stream,SNDRV_PCM_TRIGGER_START);}
static void stop(void) {assert(dpcm_fe_dai_do_trigger(&fe_stream,SNDRV_PCM_TRIGGER_STOP)==0);amp_flush();assert(amp_safe());}
int main(void) {
 amp_scope_tests();groups++;
 reset(0,0);assert(start()==0);assert(pcm_sends()==2 && pcm_early()==2);
 assert(event_pos(200)<event_pos(50));amp_flush();assert(amp_all_ready());stop();groups++;
 puts("release3_start_gap=reproduced|pcm_before_backend=yes|sound_devices=0");
 reset(1,0);assert(start()==0);assert(pcm_sends()==2 && pcm_early()==2);
 assert(event_pos(50)<event_pos(200));amp_flush();stop();groups++;
 puts("post_only_gap=reproduced|backend_before_pcm=yes|amplifier_ready_before_pcm=no|sound_devices=0");
 reset(0,1);assert(start()==0);assert(pcm_early()==2);stop();groups++;
 puts("sync_only_gap=reproduced|pcm_before_backend=yes|sound_devices=0");
 reset(1,1);assert(start()==0);assert(pcm_sends()==2 && pcm_early()==0 && amp_all_ready());
 assert(event_pos(50)<event_pos(100) && event_pos(100)<event_pos(101) && event_pos(101)<event_pos(200));
 stop();assert(event_pos(300)<event_pos(400));groups++;
 reset(1,1);amp_fault(0,1);assert(start()==-ETIMEDOUT && pcm_sends()==0 && amp_safe());amp_flush();groups++;
 reset(1,1);amp_fault(1,2);assert(start()==-EIO && pcm_sends()==0);amp_flush();assert(amp_safe());groups++;
 reset(1,1);amp_fault(1,3);assert(start()==-EIO && pcm_sends()==0);amp_flush();assert(amp_safe());groups++;
 reset(1,1);backend_error=-EIO;assert(start()==-EIO && pcm_sends()==0 && amp_safe());groups++;
 reset(1,1);nonatomic=0;assert(start()==-EWOULDBLOCK && pcm_sends()==0 && amp_safe());groups++;
 for(int id=1;id<=4;id++) {
  reset(1,1);fe_id=id;
  assert(amp_command(0,SNDRV_PCM_TRIGGER_START,1,id,0,1)==0);
  assert(amp_pending()==1 && !amp_all_ready());
  assert(links[id].trigger[0]==SND_SOC_DPCM_TRIGGER_PRE && links[id].trigger[1]==SND_SOC_DPCM_TRIGGER_PRE);
 }
 groups++;
 reset(1,1);board=0;assert(amp_command(0,SNDRV_PCM_TRIGGER_START,1,0,0,0)==0 && amp_pending()==1);groups++;
 reset(1,1);backend_data.voice_bridge[0]=true;
 assert(q6apm_lpass_dai_trigger(&be_stream,SNDRV_PCM_TRIGGER_START,&dais[0])==0);
 assert(event_count==0 && !backend_data.is_port_started[0]);groups++;
 for(int i=0;i<7;i++) {
  reset(1,1);assert(links[i].trigger[1]==SND_SOC_DPCM_TRIGGER_PRE);
  assert(links[i].trigger[0]==(i==0?SND_SOC_DPCM_TRIGGER_POST:SND_SOC_DPCM_TRIGGER_PRE));
 }
 groups++;
 for(int cycle=0;cycle<100;cycle++) {
  reset(1,1);assert(start()==0 && pcm_sends()==2 && pcm_early()==0);stop();
  assert(amp_safe() && !amp_pending());
 }
 groups++;
 printf("audio_start_order_test=ready|groups=%u|cycles=100|real_asoc_order=yes|real_q6_queue=yes|real_q6_backend=yes|two_real_amp_lifecycles=yes|errors_block_pcm=yes|voice_scope=excluded|sound_devices=0|acoustic_verdict=not-tested\n",groups);
}
'''

with tempfile.TemporaryDirectory(prefix='marble-audio-start-order-') as temp:
    root = Path(temp)
    files = []
    for name, body in [('amp', amp_c), ('pcm', pcm_c),
                       ('asoc', api + asoc_prelude + asoc_functions + asoc_tests)]:
        path = root / (name + '.c')
        path.write_text(body)
        files.append(str(path))
    subprocess.run([a.cc, '-std=gnu11', '-O1', '-g', '-Wall', '-Wextra', '-Werror',
                    '-Wno-unused-function', '-Wno-unused-parameter',
                    '-fsanitize=address,undefined', *files, '-o', str(root / 'test')], check=True)
    subprocess.run([str(root / 'test')], check=True)
