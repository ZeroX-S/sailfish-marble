#!/usr/bin/env python3
"""Compile real helpers after topology-created FEs appear; no audio devices."""
import argparse
import re
import subprocess
import tempfile
from pathlib import Path

def function(source, name):
    match = re.search(r'^(?:static )?(?:[\w*]+\s+)+\b' + re.escape(name) + r'\([^;]+?\n\{', source, re.M)
    assert match, name
    return source[match.start():source.index('\n}', match.start()) + 2]

p=argparse.ArgumentParser(description=__doc__)
p.add_argument('candidate',type=Path)
p.add_argument('previous',type=Path)
p.add_argument('soc_pcm',type=Path)
p.add_argument('soc_core',type=Path)
p.add_argument('soc_topology',type=Path)
p.add_argument('--cc',default='cc')
a=p.parse_args()
candidate,previous,pcm,core,topology=(x.read_text() for x in [a.candidate,a.previous,a.soc_pcm,a.soc_core,a.soc_topology])
assert 'for_each_card_rtds' in function(candidate,'marble_media_trigger_order')
assert 'for_each_card_prelinks' in function(previous,'marble_media_trigger_order')
assert candidate.count('marble_media_trigger_order(card)')==1
late=function(candidate,'marble_audio_late_probe')
assert late.index('marble_amps_off')<late.index('marble_voice_routes')<late.index('marble_media_trigger_order')
assert 'card->late_probe = marble_audio_late_probe;' in candidate
assert core.index('ret = soc_probe_link_components(card);')<core.index('ret = soc_init_pcm_runtime(card, rtd);')<core.index('ret = snd_soc_card_late_probe(card);')<core.index('ret = snd_card_register(card->snd_card);')
assert 'dai_drv->id = le32_to_cpu(pcm->dai_id);' in topology
assert 'link->id = le32_to_cpu(pcm->pcm_id);' in topology

prelude=r'''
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
enum snd_soc_dpcm_trigger {SND_SOC_DPCM_TRIGGER_PRE,SND_SOC_DPCM_TRIGGER_POST};
struct snd_soc_dai_link {int id;bool dynamic,no_pcm,nonatomic;const char *name;enum snd_soc_dpcm_trigger trigger[2];};
struct snd_soc_dai_driver {int id;};
struct snd_soc_dai {struct snd_soc_dai_driver *driver;};
struct snd_pcm_substream;
struct snd_pcm {bool nonatomic;struct {struct snd_pcm_substream *substream;} streams[2];};
struct snd_soc_pcm_runtime {void *dev;struct snd_soc_dai_link *dai_link;struct snd_soc_dai *cpu;struct snd_pcm *pcm;struct {int runtime_update,state;} dpcm[2];};
struct snd_soc_dapm_context {int unused;};
struct snd_soc_card {void *dev;struct snd_soc_dai_link *dai_link;int num_links;struct snd_soc_pcm_runtime *rtd[8];int nrtd;struct snd_soc_dapm_context dapm;};
struct snd_pcm_substream {int stream;void *runtime;struct snd_soc_pcm_runtime *rtd;};
#define for_each_card_prelinks(c,i,l) for((i)=0;(i)<(c)->num_links&&((l)=&(c)->dai_link[i]);(i)++)
#define for_each_card_rtds(c,r) for(int _n=0;_n<(c)->nrtd&&((r)=(c)->rtd[_n]);_n++)
static int events[64],nevents;
static void record_event(int event){assert(nevents<64);events[nevents++]=event;}
#define dev_info(...) record_event(3)
#define dev_err(...) ((void)0)
#define dev_dbg(...) ((void)0)
#define snd_soc_ret(dev,ret,...) (ret)
static struct snd_soc_dai *snd_soc_rtd_to_cpu(struct snd_soc_pcm_runtime *rtd,int index){assert(index==0);return rtd->cpu;}
static bool marble_voice_fe(struct snd_soc_pcm_runtime *rtd){return rtd->cpu&&rtd->cpu->driver&&(rtd->cpu->driver->id==3||rtd->cpu->driver->id==4);}
static struct snd_soc_dapm_context *snd_soc_card_to_dapm(struct snd_soc_card *c){return &c->dapm;}
static void snd_soc_dapm_mutex_lock(struct snd_soc_dapm_context *d){(void)d;}
static void snd_soc_dapm_mutex_unlock(struct snd_soc_dapm_context *d){(void)d;}
static int amps_off_error,routes_error,backend_error;
static int marble_amps_off(struct snd_soc_dapm_context *d){(void)d;record_event(1);return amps_off_error;}
static int marble_voice_routes(struct snd_soc_card *c){(void)c;record_event(2);return routes_error;}
static struct snd_soc_pcm_runtime *snd_soc_substream_to_rtd(struct snd_pcm_substream *s){return s->rtd;}
static unsigned writes,early_writes;static bool amp_ready,registered;
static int soc_pcm_trigger(struct snd_pcm_substream *s,int cmd){
 assert(registered);(void)s;
 if(cmd==SNDRV_PCM_TRIGGER_START){record_event(30);writes+=2;if(!amp_ready)early_writes+=2;}
 if(cmd==SNDRV_PCM_TRIGGER_STOP)record_event(40);
 return 0;
}
static int dpcm_be_dai_trigger(struct snd_soc_pcm_runtime *fe,int stream,int cmd){
 (void)fe;(void)stream;
 if(cmd==SNDRV_PCM_TRIGGER_START){record_event(20);if(backend_error)return backend_error;amp_ready=true;}
 if(cmd==SNDRV_PCM_TRIGGER_STOP){record_event(50);amp_ready=false;}
 return 0;
}
'''
functions='\n'.join([
 function(previous,'marble_media_trigger_order').replace('marble_media_trigger_order(', 'marble_media_trigger_order_early('),
 function(candidate,'marble_media_trigger_order'),late,
 function(pcm,'dpcm_dai_trigger_fe_be'),function(pcm,'dpcm_fe_dai_do_trigger'),
])
fixture=r'''
static struct snd_soc_dai_link links[8];
static struct snd_soc_pcm_runtime runtimes[8];
static struct snd_soc_dai cpus[8];static struct snd_soc_dai_driver drivers[8];
static struct snd_pcm pcms[8];static struct snd_pcm_substream streams[8];
static struct snd_soc_card card;
static void add_runtime(int n,int id,bool dynamic,bool be,bool playback){
 links[n]=(struct snd_soc_dai_link){.id=id,.dynamic=dynamic,.no_pcm=be,.nonatomic=true,.name="fixture"};
 drivers[n].id=id;cpus[n].driver=&drivers[n];pcms[n].nonatomic=true;
 streams[n]=(struct snd_pcm_substream){.stream=playback?0:1,.rtd=&runtimes[n],.runtime=NULL};
 pcms[n].streams[playback?0:1].substream=&streams[n];
 runtimes[n]=(struct snd_soc_pcm_runtime){.dai_link=&links[n],.cpu=&cpus[n],.pcm=&pcms[n]};
 card.rtd[card.nrtd++]=&runtimes[n];
}
static void reset(void){
 memset(links,0,sizeof links);memset(runtimes,0,sizeof runtimes);memset(cpus,0,sizeof cpus);
 memset(drivers,0,sizeof drivers);memset(pcms,0,sizeof pcms);memset(streams,0,sizeof streams);
 card=(struct snd_soc_card){.dai_link=links,.num_links=4};
 amps_off_error=routes_error=backend_error=0;writes=early_writes=0;amp_ready=registered=false;nevents=0;
 /* The DT prelinks contain BEs; the machine appends private voice FEs. */
 add_runtime(0,56,false,true,true);add_runtime(1,120,false,true,false);
 add_runtime(2,3,true,false,true);add_runtime(3,4,true,false,false);
}
static void topology_load(void){add_runtime(4,0,true,false,true);add_runtime(5,1,true,false,true);add_runtime(6,2,true,false,false);}
static void assert_other_orders(void){for(int n=0;n<7;n++){assert(links[n].trigger[1]==SND_SOC_DPCM_TRIGGER_PRE);if(n!=4)assert(links[n].trigger[0]==SND_SOC_DPCM_TRIGGER_PRE);}}
static int position(int event){for(int n=0;n<nevents;n++)if(events[n]==event)return n;return -1;}
int main(void){
 unsigned groups=0;
 reset();marble_media_trigger_order_early(&card);topology_load();registered=true;
 assert(links[4].trigger[0]==SND_SOC_DPCM_TRIGGER_PRE);
 assert(!dpcm_fe_dai_do_trigger(&streams[4],SNDRV_PCM_TRIGGER_START));assert(early_writes==2);groups++;
 puts("runtime_registration_negative=reproduced-old-early-helper|topology_media_created_late=1|early_sends=2");
 reset();marble_media_trigger_order_early(&card);topology_load();assert(!marble_audio_late_probe(&card));
 assert(position(1)<position(2)&&position(2)<position(3));assert(links[4].trigger[0]==SND_SOC_DPCM_TRIGGER_POST);assert_other_orders();
 assert(streams[4].runtime==NULL);registered=true;nevents=0;
 assert(!dpcm_fe_dai_do_trigger(&streams[4],SNDRV_PCM_TRIGGER_START));assert(writes==2&&!early_writes);assert(position(20)<position(30));
 nevents=0;assert(!dpcm_fe_dai_do_trigger(&streams[4],SNDRV_PCM_TRIGGER_STOP));assert(position(40)<position(50));groups++;
 reset();topology_load();assert(!marble_audio_late_probe(&card));registered=true;backend_error=-EIO;
 assert(dpcm_fe_dai_do_trigger(&streams[4],SNDRV_PCM_TRIGGER_START)==-EIO);assert(!writes);groups++;
 reset();assert(marble_audio_late_probe(&card)==-EINVAL);assert(!registered);groups++;
 reset();topology_load();links[4].id=7;assert(marble_audio_late_probe(&card)==-EINVAL);assert(links[4].trigger[0]==SND_SOC_DPCM_TRIGGER_PRE);groups++;
 reset();topology_load();drivers[5].id=0;assert(marble_audio_late_probe(&card)==-EINVAL);assert_other_orders();groups++;
 reset();topology_load();pcms[4].nonatomic=false;assert(marble_audio_late_probe(&card)==-EINVAL);groups++;
 reset();topology_load();links[4].nonatomic=false;assert(marble_audio_late_probe(&card)==-EINVAL);groups++;
 reset();topology_load();runtimes[4].pcm=NULL;assert(marble_audio_late_probe(&card)==-EINVAL);groups++;
 reset();topology_load();pcms[4].streams[0].substream=NULL;assert(marble_audio_late_probe(&card)==-EINVAL);groups++;
 reset();topology_load();cpus[4].driver=NULL;assert(marble_audio_late_probe(&card)==-EINVAL);groups++;
 reset();topology_load();runtimes[4].cpu=NULL;assert(marble_audio_late_probe(&card)==-EINVAL);groups++;
 reset();topology_load();links[4].dynamic=false;assert(marble_audio_late_probe(&card)==-EINVAL);groups++;
 reset();topology_load();links[4].no_pcm=true;assert(marble_audio_late_probe(&card)==-EINVAL);groups++;
 reset();topology_load();drivers[4].id=1;assert(marble_audio_late_probe(&card)==-EINVAL);groups++;
 reset();topology_load();amps_off_error=-EIO;assert(marble_audio_late_probe(&card)==-EIO);assert(position(1)==0&&position(2)<0&&position(3)<0);groups++;
 reset();topology_load();routes_error=-EIO;assert(marble_audio_late_probe(&card)==-EIO);assert(position(1)==0&&position(2)==1&&position(3)<0);groups++;
 reset();topology_load();assert(!marble_audio_late_probe(&card));registered=true;nevents=0;
 assert(!dpcm_fe_dai_do_trigger(&streams[5],SNDRV_PCM_TRIGGER_START));assert(early_writes==2);assert_other_orders();groups++;
 printf("runtime_registration_contract=ready|groups=%u|late_created_FE=covered|real_ASoC_trigger=compiled|STOP_order=verified|other_FE_and_capture_order=preserved|no_sound_devices=1\n",groups);
 return 0;
}
'''
with tempfile.TemporaryDirectory(prefix='marble-runtime-registration-') as tmp:
    source=Path(tmp)/'contract.c';binary=Path(tmp)/'contract'
    source.write_text(prelude+'\n'+functions+'\n'+fixture)
    subprocess.run([a.cc,'-std=gnu11','-O1','-g','-Wall','-Wextra','-Werror','-fsanitize=address,undefined','-fno-omit-frame-pointer',str(source),'-o',str(binary)],check=True)
    subprocess.run([str(binary)],check=True,timeout=15)
