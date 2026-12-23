#!/usr/bin/env python3
"""Validate results from the private PulseAudio fixture, including tagged streams."""
from pathlib import Path
import sys,re
s=Path(sys.argv[1]).read_text()
steps=[tuple(map(int,m)) for m in re.findall(r'^requested=(\d+)\|step=(\d+)\|volume=(\d+)$',s,re.M)]
assert [k for k,_,_ in steps]==list(range(12))+list(range(10,-1,-1))
assert all(key==reported for key,reported,_ in steps)
values=[v for _,_,v in steps]
assert values==values[::-1] and values[0]==0 and values[11]==65536
assert all(x<y for x,y in zip(values[:11],values[1:12]))
roles={name:(role,int(vol)) for name,vol,role in re.findall(
    r'^role_in=([^\n]+)\n\s*Volume: front-left: (\d+)[^\n]+\n\s*media.role = "([^"]+)"',s,re.M)}
for label in ('media','video','music','x-maemo','game'):
    assert roles[label]==('x-maemo',0),label
for label in ('phone','voip','event','camera-shutter','alarm'):
    assert roles[label][0]==label and roles[label][1]>0,label
assert 'real_audio_daemon_unchanged=1' in s and 'phone_probe_exit=0' in s
print('Volume policy passed, 23 step changes, 12 levels, 10 stream roles, no hardware source or output.')
