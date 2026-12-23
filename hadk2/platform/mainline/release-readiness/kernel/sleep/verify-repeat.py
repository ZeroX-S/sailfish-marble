"""Check the independent end-to-end rerun of both timed-wakeup packages."""
from pathlib import Path
import sys,runpy,json
here=Path(__file__).resolve().parent
v=runpy.run_path(str(here/'verify.py'))
def confirm(d,tag):
    def data(label):return (d/(label+tag+'.log')).read_text()
    s=data('rtc')
    v['safe'](s)
    v['exact'](s,'pl031_cycle=pass','stage=after|success=1|failed=0|irq=')
    cancel=v['client'](data('cancel'),True)
    rows={}
    for name in ('rpm','slow-rpm','timing-rpm','slow-timing-rpm'):
        rows[name]=v['integrated'](data(name),name.startswith('slow-'),True,'timing-' in name)
    v['exact']((d/'repeat-final.log').read_text(),'cancel_ms '+str(cancel),'paired=pass|cases=4|phone=0')
    return rows
if __name__=='__main__':print(json.dumps(confirm(Path(sys.argv[1]),'202612190410'),indent=2,sort_keys=True))
