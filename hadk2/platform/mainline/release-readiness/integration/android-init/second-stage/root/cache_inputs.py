"""Bounded package input transaction. No existing release root or RPM is touched."""
import sys,os,re,subprocess
from pathlib import Path
here=Path(__file__).resolve().parent
sys.path.insert(0,str(here.parent))
import set10
from set10 import get,checked,need,edit,use,receive
BATCH='input2'
def scope(d):
    need(d.name=='halium-loops-20261219' and os.getuid()!=0 and d.stat().st_mode&0o077==0,'workspace')
    t=d/'root-session'
    need(t.is_dir() and t.resolve()==t and t.stat().st_mode&0o077==0,'test workspace')
    return t
def source(d):
    pkgs,files,script=get(d)
    old=checked(d/'input1/inputs.sha256','efbee5bec02f65fe827b7940cafd39f63995af3868367cc765d0b149a78e9e26')
    need(old==files['inputs.sha256'] and (d/'input1/invoke.sh').read_text()==script,'existing receipt')
    return pkgs,files,script
def label(d,finished=True):
    stage=scope(d)/BATCH
    text=(stage/'run.log').read_text()
    key,=re.findall(r'^input=(mbl-clean10[.][a-zA-Z0-9]{8})$',text,re.M)
    need(key!=set10.cache(d),'wrong cache')
    need((stage/'inputs.sha256').read_bytes()==(d/'input1/inputs.sha256').read_bytes(),'packages')
    if finished:
        need(text.endswith('result=0|cache=1\nphone_exit=0\n') and text.count(set10.LAST+'  -')==2 and
             'files=795|input_sha=efbee5bec02f65fe827b7940cafd39f63995af3868367cc765d0b149a78e9e26|' in text,'input')
    return key
def retirement(d):
    old=set10.clear(d)
    need((d/'retire.sh').read_text()==old,'original cleanup')
    return old.replace(set10.cache(d),label(d))
if __name__=='__main__':
    os.umask(0o077)
    d=Path(sys.argv[1]).resolve()
    t=scope(d)
    if sys.argv[2:]==['--retirement']:print(retirement(d),end='')
    elif len(sys.argv)==4 and sys.argv[2]=='--stage':
        items=source(d)
        with use(receive,recipe=lambda _:items):sys.exit(receive.stream(t,BATCH,Path(sys.argv[3])))
    else:raise ValueError('action')
