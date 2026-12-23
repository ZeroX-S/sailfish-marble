#!/usr/bin/env python3
"""Compare the two real codec paths with identical in-memory I2C and real ACF inputs."""
from pathlib import Path
import hashlib, json, os, re, subprocess as sp, sys, tempfile
fixture,before,after=map(Path,sys.argv[1:])
def digest(p):return hashlib.sha256(p.read_bytes()).hexdigest()
assert digest(fixture)=='a2a4cfece56c355237b3641e1c928a8f7f3bbd4129ef1ec1f7cc2ccede7c08ba'
assert digest(before/'aw88261.c')=='55c4c1cc28c19d786101d91d815b7f57cded73cbaa415849829428c82a472623'
assert digest(after/'aw88261.c')=='bc723eb2a58d8371462db9095950cfcdfd98c93521b4401fffa1531ce4d9e835'

def function(s,name):
    m=re.search(r'^static (?:int|bool|unsigned int) '+name+r'\(',s,re.M)
    assert m,name
    return s[m.start():s.index('\n}',m.end())+2]

def replay(src):
    base=fixture.read_text().split('\nint main(void)')[0]
    c=(src/'aw88261.c').read_text()
    l=(src/'aw88263s-lifecycle.h').read_text()
    for t,names in [(c,['aw88261_dev_reg_update','aw88261_reg_update','aw88261_dev_set_volume']),
                    (l,['aw88263s_start_requested','aw88263s_start_locked'])]:
        for name in names: base=base.replace(function(base,name),function(t,name))
    base=base.replace('int chip_id,','int channel;int chip_id,').replace('int lock;','int lock;bool media_legacy_request,media_legacy_applied;struct delayed_work start_work;')
    base=base.replace('const char **prof_name_list','char **prof_name_list')
    base=base.replace('static int regmap_read(','''static int read_error;
static int regmap_read(''').replace('if(r==1 && status_index','if(r==2 && read_error && --read_error==0)return -EIO;\n if(r==1 && status_index')
    base=base.replace('record(1,r,*value,0);return 0;', 'record(1,r,*value,0);if(r==2)m->words[r]=0;return 0;')
    base=base.replace('#define dev_info(...) ((void)0)', r'''static int observed,read_rc_seen;
static unsigned int flags_seen,next_seen;
static void log_stop(unsigned channel,unsigned gen,unsigned legacy,int err,unsigned a,unsigned b,int rc) {
 assert(gen==3 && channel<2 && legacy<2 && rc==err);
 ++observed;flags_seen=a;next_seen=b;read_rc_seen=err;
}
#define dev_info(...) ((void)0)''')
    base=base.replace('static bool of_machine_is_compatible','static int other_machine;\nstatic bool of_machine_is_compatible').replace('return !strcmp(n,"xiaomi,marble")','return !other_machine && !strcmp(n,"xiaomi,marble")')
    if src==after:
        base=base.replace('#include "aw88263s-v9-registers.h"','''#undef dev_info
#define dev_info(dev,fmt,...) do { if (!strncmp(fmt, "marble_aw_stop|",15)) capture_log(fmt, __VA_ARGS__); } while(0)
#include <stdarg.h>
static void capture_log(const char *fmt,...) {
  va_list args;va_start(args,fmt);unsigned int ch=va_arg(args,unsigned int),g=va_arg(args,unsigned int);
  int enabled=va_arg(args,int),err=va_arg(args,int);unsigned a=va_arg(args,unsigned int),b=va_arg(args,unsigned int);
  int rc=va_arg(args,int);va_end(args);log_stop(ch,g,enabled,err,a,b,rc);
}
#include "aw88263s-v9-registers.h"
#undef dev_info
#define dev_info(...) ((void)0)''')
        base=base.replace('int channel;int chip_id,','unsigned channel;int chip_id,')
        idx=base.index('static int aw88261_dev_reg_update(')
        base=base[:idx]+function(c,'aw88261_dev_get_prof_name')+'\n#define dev_name(x) ((char *)(x))\n'+function(c,'aw88263s_match_top_music')+'\n'+base[idx:]
    base+='\nstatic bool marble_top_legacy=true;\n#define cancel_delayed_work_sync(work) ((void)0)\n'
    base+='\n'.join(function(l,n) for n in ('aw88263s_power_down_locked','aw88263s_start_sync','aw88263s_stop_sync'))
    base+='\n#define CANDIDATE '+str(int(src==after))+'\n'
    main=Path(__file__).with_name('test-media.c').read_text()
    with tempfile.TemporaryDirectory() as tmp:
        f=Path(tmp)/'run.c';exe=f.with_suffix('')
        f.write_text(base+main)
        sp.run([os.environ.get('CC','cc'),'-std=c11','-O1','-Wall','-Wextra','-Werror','-Wno-unused-function',
                '-Wno-unused-variable','-Wno-unused-parameter','-fsanitize=address,undefined','-fno-sanitize-recover=all',
                '-I',str(src),str(f),'-o',str(exe)],check=True)
        return [json.loads(row) for row in sp.check_output([exe],text=True).splitlines()]

left,right=replay(before),replay(after)
assert len(left)==len(right)==6*16
diff=[]
for old,new in zip(left,right):
    assert all(old[k]==new[k] for k in ('profile','scenario','start_ret','stop_ret','split'))
    assert len(old['ops'])==len(new['ops'])
    changed=[(a,b) for a,b in zip(old['ops'],new['ops']) if a!=b]
    if changed:
        assert old['profile']==0 and old['scenario'] in [0,3,4,5,6,14,15]
        for a,b in changed:
            assert a[0]==b[0] and a[0] in [1,2] and a[1]==b[1]==4 and a[2]^b[2]==0x8000 and a[3]==b[3]
        assert old['words'][4]^new['words'][4]==0x8000
        diff.append([old['scenario'],len(changed)])
    assert all(a==b for j,(a,b) in enumerate(zip(old['words'],new['words'])) if j!=4)
assert [a for a,b in diff]==[0,3,4,5,6,14,15],diff
print(json.dumps(dict(cases=len(left),identical=len(left)-len(diff),different=diff,
        changed_field='top Music SYSCTRL[15] only',rc_preserved=True,additional_i2c_ops=0,
        gain_or_tdm_slot_changes=0,real_hardware=False),indent=2))
