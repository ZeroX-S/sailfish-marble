"""Check stock and patched D-Bus snapshots plus independent Qt deliveries."""
import json
from pathlib import Path
import re
import sys

def check(folder):
    result={}
    for key in ('stock','patched','dark-stock','dark','no-source'):
        s=(folder/(key+'.log')).read_text()
        assert 'channel='+key+'\n' in s and s.count(': OK')>=2
        data=[(int(t),int(x)) for t,x in re.findall(r'^stage=\w+\|\(\(uint64 (\d+), uint32 (\d+)\),\)$',s,re.M)]
        qt={k:int(v) for k,v in re.findall(r'^sensor\|(QLightSensor|QAmbientLightSensor)\|[a-z0-9.=]+\|catalog=1\|matched=1\|started=1\|callbacks=\d+\|increasing=(\d+)\|span=\d+\|active_after=0$',s,re.M)}
        assert len(qt)==2,(key,qt)
        vals=[v for t,v in data]
        times=[t for t,v in data]
        present=key in ('patched','dark')
        expect=[0,0,75,75,480,0] if key in ('stock','patched') else [0] if key=='no-source' else [0,0]
        assert vals==expect,(key,vals)
        if present:
            assert times[0]>0 and all(a<b for a,b in zip(times,times[1:]))
            assert all(v>=(4 if key=='patched' else 1) for v in qt.values()),qt
        else:
            assert all(t==0 for t in times)
            assert all(v==(3 if key=='stock' else 0) for v in qt.values())
        result[key]=dict(lux=vals,dbus_time_advances=present,fresh_qt=qt)
    return dict(scope='isolated-5.3.0.26-sensorfw-0.15.3',fixtures=result,phone_screen_validated=False)

if __name__=='__main__':
    if not __debug__:sys.exit('Run without -O')
    print(json.dumps(check(Path(sys.argv[1])),indent=2))
