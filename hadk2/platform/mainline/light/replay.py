"""Recreate measured inputs offline and check that both archived guards are equivalent."""
import sys,ast,subprocess,runpy,re,json
from pathlib import Path
from live import need,here
from check import timing,simulated,main
from display import apply
from offset import pin
from roundtrip import session
from abi import compare
def canonical(s):
    # The two generated host-side wrappers use an intermediate shell variable
    # in one revision. Retain the exact path and digest requirement in both.
    key='5b3fd6d49b9af0f2723776df47f3ecf3c6eee280d82190aebe01d784471bdf96'
    ch='/proc/$p/root/usr/lib64/sensord-qt5/libalssensor-qt5.so'
    long=f'''ch_root={ch}
[ "$(sha256sum "$ch_root"|cut -c1-64)" = {key} ]
ch_id=$(stat -Lc %d:%i "$ch_root")'''
    short=f'''ch_id=$(stat -Lc %d:%i "{ch}")
[ "$(sha256sum "{ch}"|cut -c1-64)" = {key} ]'''
    need(s.count(long)+s.count(short)==1,'channel identity')
    return s.replace(long,short)
def replay(d):
    for f in here.glob('*.py'):ast.parse(f.read_text())
    for f in here.glob('*.sh'):subprocess.run(['sh','-n',f],timeout=4,check=True)
    need(main(d)==json.loads((d/'results.json').read_text()),'phone result')
    need(json.loads(json.dumps(compare(d)))==json.loads((d/'abi.json').read_text()),'display ABI')
    need(pin(d.parent)=='0x3d0f0' and apply(d)[1]==(d/'display1/display.c').read_text(),'display input')
    q=runpy.run_path(str(here/'qt-trial.py'))
    for name,mode in [('active1','apply'),('active2','live'),('undo1','restore')]:
        data,script=q['generate'](d,mode)
        need(data==(d/(name+'.tar')).read_bytes() and canonical(script)==canonical((d/(name+'.sh')).read_text()),name)
    for n,case in enumerate(['patch','standard','none','late'],1):
        data,s=session(d,case)
        need(data==(d/f'cycle{n}.tar').read_bytes() and s==(d/f'cycle{n}.sh').read_text(),case)
    # Remove or alter a critical observation. Reject the altered record even
    # when the rest of the experiment still reports a zero process status.
    trace=next(d.glob('wake-trace-*.log')).read_text()
    mce=(d/'cycle1.log').read_text()
    tests=0
    for text,fun,keys in [
       (trace,timing,['level=1\n','ok=0','trace_loss=0','drm_panel_enable issuer=driver','msm_dsi_host_power_on issuer=driver','level=859','phase=off','active_probes=0']),
       (mce,lambda s:simulated(s,0),['module_count=25','before_ack=0|new_power=0','exit_mce=0','sample=34|','driver=tmpfs|ui=private','memory=s "normal"','audio=absent'])]:
        fun(text)
        for k in keys:
            need(k in text,k)
            try:fun(text.replace(k,'corrupted',1))
            except (ValueError,AssertionError):tests+=1
            else:raise ValueError('accepted corrupt '+k)
    print('brightness_check=verified|qt_transactions=3|simulated_cases=4|refused='+str(tests))
if __name__=='__main__':replay(Path(sys.argv[1]).resolve())
