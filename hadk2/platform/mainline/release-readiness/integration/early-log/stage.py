"""Prepare early-log hooks for the verified initrd. No boot or installation."""
import gzip,os,json,sys,re,runpy,subprocess,hashlib
from pathlib import Path
from build import here,checked,sha,need
sys.path.insert(0,str(here.parent/'monitor/lifecycle'))
from pair import capsule,read_fdt,INIT,FDT,OFF,PAGE,Mapped,span,u32
FIT='998232f804680e1880b8901872f5a50049780a4139a7c60ae0ed2785c763d962'
BOOT='d58bd0cf6a4e09634605446eaf69f1e1dce39572fddd4788e5dfcf965d77e61b'
KERNEL='379b5c2428041a87e0cdcfb585598174816a253dd05cb172525f70d358a032ab'
APP='7d34e52527f4242472bd38e99c56b77b01408ae16233e4fdc9bfa6ff2daac804'
BB='52151e7f322f926b64049cdaa1410dc3ea6485525e0624b05813791c219ae933'
RESCUE='63ba890250ebd2a536ce25d8493098ebabf244eb0c61f70cff58c559dcab3ea3'
CHARGE='22af372eee449931544a57689ae612979dfd02e15edaa7024da2deb73924bf3e'
def directory(d):
    return d.parent/'monitor-lifecycle-20261219/adc-trial1'
def original(d):
    path=directory(d)/'offline-only.fit.bin'
    with path.open('rb') as handle,Mapped(handle.fileno(),0,access=1) as f:
        need(sha(f)==FIT,'base FIT')
        props=read_fdt(f)
        data=bytes(props['/images/ramdisk/data'])
        del props
    need(sha(data)==INIT,'initrd')
    return gzip.decompress(data)
def table(raw):
    rows=list(capsule['api']['entries'](raw))
    byname={name:(h,b,m) for name,h,b,m in rows}
    need(len(byname)==len(rows) and rows[-1][0]=='TRAILER!!!','entry collision')
    return byname
def hook():
    src=(here/'hook.sh').read_text()
    unit=(here/'bridge.service').read_text()
    need(src.count('READER_PIN')==src.count('UNIT_BODY')==1,'fixed hook inputs')
    src=src.replace('READER_PIN',APP).replace('UNIT_BODY',unit.rstrip())
    subprocess.run(['sh','-n'],input=src,text=True,timeout=4,check=True)
    return src
def render(d):
    begin='bb mount -t tmpfs -o mode=0755,nosuid,nodev tmpfs /run\n'
    later='bb touch /run/marble-hardware\n'
    first=hook().split('\n',1)[1]+'\nmarble_log_head || :\n'
    last='marble_log_handoff || :\n'
    text=checked(d.parent/'charge-20261219/init.preview',CHARGE).decode()
    need(runpy.run_path(str(here.parent/'charge/derive.py'))['generate']()==text,'checked charger policy')
    need(text.count(begin)==1 and text.count(later)==1,'init layout')
    result=text.replace(begin,begin+first).replace(later,last+later)
    need(result.replace(first,'').replace(last,'')==text,'non-log changes')
    need(result.index('marble_log_head || :')<result.index('pv=/dev/') and
         result.index('marble_log_handoff || :')>result.index('marble_target=$('),'order')
    subprocess.run(['sh','-n'],input=result,text=True,timeout=4,check=True)
    return result.encode()
def parts(d):
    rows=table(original(d))
    need(len(rows)==161 and sha(rows['init'][1])==RESCUE and sha(rows['bin/busybox'][1])==BB,'original init and tools')
    return {'reader':checked(d/'build1/window',APP),'busybox':rows['bin/busybox'][1],
        'hooks':hook().encode(),'unit':(here/'bridge.service').read_bytes(),
        'charge':(here.parent/'charge/charge-policy.sh').read_bytes(),'init.preview':render(d)}
if __name__=='__main__':
    os.umask(0o077)
    folder=Path(sys.argv[1]).resolve()
    need(folder.name=='early-log-20261219' and sys.argv[2:]==['--prepare'],'expected local folder')
    out=folder/'staged';out.mkdir()
    for k,b in parts(folder).items():
        (out/k).write_bytes(b);print(k,len(b),sha(b))
