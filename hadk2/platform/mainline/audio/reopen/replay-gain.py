#!/usr/bin/env python3
"""Exercise ALSA volume writes and the real codec reload/start/stop path in memory."""
import hashlib, json, os, re, subprocess, sys, tempfile
from pathlib import Path
fixture, src = map(Path, sys.argv[1:3])
assert hashlib.sha256(fixture.read_bytes()).hexdigest() == 'a2a4cfece56c355237b3641e1c928a8f7f3bbd4129ef1ec1f7cc2ccede7c08ba'
base=fixture.read_text().split('\nint main(void)')[0]
c=(src/'aw88261.c').read_text()
life=(src/'aw88263s-lifecycle.h').read_text()

def body(text, name):
    start=re.search(r'^static (?:int|bool|unsigned int) '+name+r'\(',text,re.M)
    assert start,name
    return text[start.start():text.index('\n}',start.end())+2]
for text, names in ((c,['aw88261_dev_reg_update','aw88261_reg_update','aw88261_dev_set_volume']),
                    (life,['aw88263s_start_requested','aw88263s_start_locked'])):
    for name in names:
        base=base.replace(body(base,name),body(text,name))
if 'bool alsa_target_valid;' in (src/'aw88261.h').read_text():
    base=base.replace('int lock;', 'int lock;bool alsa_target_valid;unsigned alsa_target,alsa_target_profile;')
base=base.replace('static int regmap_write(', 'static int inject_write_failure;\nstatic int regmap_write(')
base=base.replace('assert(r<128);value&=65535;', 'assert(r<128);if (inject_write_failure && r==5) return -EIO;value&=65535;')
base+=r'''
struct snd_soc_component { struct aw88261 *aw; };
struct snd_kcontrol { struct snd_soc_component *codec; void *private_value; };
struct snd_ctl_elem_value { struct {struct {int value[1];} integer;} value; };
struct soc_mixer_control {int min,max;};
#define snd_kcontrol_chip(k) ((k)->codec)
#define snd_soc_component_get_drvdata(c) ((c)->aw)
'''
base+='\n'.join([body(life,'aw88263s_set_target_volume'),body(c,'aw88261_volume_set'),body(c,'aw88261_volume_get')])
main=r'''
static int get(struct snd_kcontrol *k){
    struct snd_ctl_elem_value request={0};assert(!aw88261_volume_get(k,&request));
    return request.value.integer.value[0];
}
static int put(struct snd_kcontrol *k,int x){
    struct snd_ctl_elem_value request={0};request.value.integer.value[0]=x;
    return aw88261_volume_set(k,&request);
}
static int hw(struct aw_device *d) {
    unsigned attenuation;
    assert(!aw88263s_v9_volume_get(d,&attenuation));
    return (720-(int)attenuation)/2;
}
int main(void) {
 const char *names[]={"Music","Receiver","Voice"};struct aw_prof_desc desc[]={{0},{1},{2}};
 const int settings[]={0,1,100,200,300,330,349,360};
 for(unsigned index=0;index<6;++index) for(unsigned i=0;i<sizeof(settings)/sizeof(int);++i) {
    initial(index>=3,0);selected_profile=index;
    struct aw_device d={.regmap=&bus,.chip_id=0x2032,.prof_index=(int)(index%3),.prof_cur=(int)(index%3),.volume_desc={180,0,720},.prof_info={3,names,desc}};
    struct aw88261 a={.aw_pa=&d,.regmap=&bus,.keep_fw_i2s=true,.phase_sync=true};
    struct snd_soc_component comp={&a};
    struct soc_mixer_control span={0,360};struct snd_kcontrol k={&comp,&span};
    assert(!aw88261_reg_update(&a,true));
    int initial_level=get(&k);
    int target=settings[i];
    unsigned before=bus.count;
    assert(put(&k,-1)==-EINVAL && put(&k,361)==-EINVAL);
    assert(put(&k,target)==(target!=initial_level));
    assert(put(&k,target)==0 && get(&k)==target && bus.count==before);
    a.playback_active=a.playback_triggered=true;
    assert(!aw88263s_start_locked(&a));
    int first=get(&k),h1=hw(&d);
    assert(h1==first && !(bus.words[5]&16));
    assert(!aw88263s_v9_stop_transaction(&a) && (bus.words[5]&16));
    assert(!aw88263s_start_locked(&a));
    int second=get(&k),h2=hw(&d);assert(second==h2);
    assert(put(&k,187)==1 && hw(&d)==187);
    inject_write_failure=1;
    assert(put(&k,211)==-EIO);
    inject_write_failure=0;
    int cache=get(&k),fade=(720-(int)d.volume_desc.init_volume)/2;
    assert(!aw88263s_v9_stop_transaction(&a));
    assert(!aw88263s_start_locked(&a));
    int third=hw(&d);
    printf("%u %d %d %d %d %d %d %d\n",index,initial_level,target,first,second,cache,fade,third);
 }
}
'''
with tempfile.TemporaryDirectory() as temp:
    unit=Path(temp)/'test.c'
    binary=Path(temp)/'test'
    unit.write_text(base+'\n'+main)
    subprocess.run([os.environ.get('CC','cc'),'-std=c11','-O1','-g','-Wall','-Wextra','-Werror',
        '-Wno-unused-function','-Wno-unused-variable','-Wno-unused-parameter','-Wno-sign-compare','-fsanitize=address,undefined',
        '-fno-sanitize-recover=all','-fno-omit-frame-pointer','-I',str(src),str(unit),'-o',str(binary)],check=True)
    results=[dict(zip('profile default requested first reopened cache_on_error fade_on_error after_active_change'.split(),map(int,line.split()))) for line in subprocess.check_output([binary],text=True).splitlines()]
assert len(results)==48
if 'bool alsa_target_valid;' in (src/'aw88261.h').read_text():
    assert all(r['requested']==r['first']==r['reopened'] and r['cache_on_error']==r['fade_on_error']==r['after_active_change']==187 for r in results)
print(json.dumps(dict(cases=len(results),first_mismatch=sum(x['requested']!=x['first'] for x in results),reopen_mismatch=sum(x['requested']!=x['reopened'] for x in results),
    failed_write_cache_mismatch=sum(x['cache_on_error']!=x['fade_on_error'] for x in results),transport='simulated I2C, literal codec and ALSA callbacks',results=results),indent=2))
