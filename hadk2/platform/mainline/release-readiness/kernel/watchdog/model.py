#!/usr/bin/env python3
"""Isolated native regression. Nothing here loads a kernel module."""
from derive import *
import fcntl
sys.path.insert(0,str(here.parents[1]/'als/events'))
import build

def section(txt,begin,end):
    need(txt.count(begin)==1 and txt.count(end)==1,(begin,end))
    return txt[txt.index(begin):txt.index(end,txt.index(begin))]
def inputs(d):
    before,after,_=derive(d)
    parts={k:(here/k).read_text() for k in ('life.c','discovery.inc')}
    for name,src in [('old',before),('new',after)]:
        a=src[SCM]
        fn='static void qcom_scm_gunyah_wdt_init('
        b=a.index(fn)
        start=b if name=='old' else a.index('static ssize_t wdt_uid_show(')
        text=a[start:a.index('\n}',b)+3]
        if name=='old':text=text.replace('qcom_scm_gunyah_wdt_init','original_scm_probe')
        parts['scm-'+name+'.inc']=text
        wdt=src[WDT]
        common=section(wdt,'#define GUNYAH_WDT_SMCCC_CALL_VAL','static int gunyah_wdt_call(')
        if name=='old':parts['constants.inc']=common
        need(common==parts['constants.inc'],'transport constants')
        operations=section(wdt,'static int gunyah_wdt_'+('start' if name=='old' else 'arm')+'(',
            'static int gunyah_wdt_get_time_since_last_ping(')
        operations+=section(wdt,'static int gunyah_wdt_probe(','static void gunyah_wdt_remove(')
        operations+=section(wdt,'static int gunyah_wdt_suspend(','static DEFINE_SIMPLE_DEV_PM_OPS(')
        for token in ('start','arm','set_timeout','stop','ping','suspend','resume','probe'):
            operations=operations.replace('gunyah_wdt_'+token+'(',name+'_'+token+'(')
        parts['driver-'+name+'.inc']=operations
    ds=d.parent/'adaptation-rc1-20261218/ref/dsme-0.84.9/dsme'
    src=verified(ds/'dsme-wdd-wd.c','d974992cda67dd5fb42b837a644ec30b171c4e91408f8860e09e432b2bb4eccf').decode()
    hdr=verified(ds/'dsme-wdd-wd.h','6584bdd7b849ddfdcd8aecc6b7fcc5496ab283818986c825619f29b95fb64df6').decode()
    periods=re.findall(r'^#define DSME_(?:SHORTEST_WD_PERIOD|HEARTBEAT_INTERVAL) .+$',hdr,re.M)
    need(len(periods)==2 and src.count('open(')==src.count('ioctl(wd_fd[i], WDIOC_SETTIMEOUT, &tmp)')==src.count('close(')==1,'DSME inputs')
    parts['dsme.inc']=src[:src.index('#include ')]+('\n'.join(periods)+'\n')+src[src.index('#define DSME_STATIC_STRLEN'):]
    combined='\n'.join(parts.values())
    need(all(x not in combined for x in ('arm_smccc_1_1_smc(', 'arm_smccc_1_1_hvc(', 'gunyah_wdt_restart(', 'asm volatile','system(')),'forbidden operations')
    need('#define open mock_open' in combined and '#define gunyah_wdt_call fake_transport' in combined,'mock boundary')
    return {k:v.encode() for k,v in parts.items()}
def tool_view(d):
    known=d.parent/'confirmation-20261219/build1'
    hashes=verified(known/'inputs.sha256','daf0c9b7ccb2d9be6c956f25c154c377e2d1d4e9d0f256b4b3d9dc8110e0bc2f').decode()
    parts={}
    for line in hashes.splitlines():
        h,name=line.split()
        if name.startswith('tools/'):
            p=d.parent/'usb-supply-20261219'/name
            need(build.digest(p)==h and not p.is_symlink(),p)
            parts[name]=p
    need(len(parts)==11,'toolchain')
    return parts
def scripts():
    need(build.digest(Path(build.__file__))=='0bd54366aa8d73c24ac0370e67fd4739ba67f343392ff4f7c5e26f2ccdff0545','builder')
    build.names=['lifecycle']
    ext,inner=build.scripts()
    inner=change(inner,'size=448m','size=288m')
    inner=change(inner,' rm "$r/in.cpio"', ' rm "$r/in.cpio"\n sleep 0.5')
    return ext,inner
def run(d,slot,binding):
    cmd=build.transport(binding)
    with Path(build.__file__).open('rb') as lock:
        fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        parts=tool_view(d)
        payload=inputs(d)
        ext,inner=scripts()
        out=d/slot;out.mkdir()
        for n,b in payload.items():
            path=out/n;path.write_bytes(b);parts['source/'+n]=path
        build.submit(cmd,out,parts,ext,inner,here/'model-build.sh')
if __name__=='__main__':
    os.umask(0o077)
    d=Path(sys.argv[2]).resolve()
    need(d.name=='watchdog-20261219' and os.getuid()!=0,'workspace')
    need(inspect(d)==json.loads((d/'patches.json').read_text()),'patch integrity')
    if sys.argv[1]=='--prepare':
        for name,blob in inputs(d).items():print(name,len(blob),sha(blob))
    else:
        need(len(sys.argv)==5 and sys.argv[1]=='--model' and re.fullmatch('run[0-9]+',sys.argv[3]),'--model DIR runN binding')
        run(d,sys.argv[3],Path(sys.argv[4]))
