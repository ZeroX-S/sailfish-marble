#!/usr/bin/env python3
"""Wait for the first actual DSME/IPHB refresh. No simulated time, device nodes or wakeups."""
from pathlib import Path
import subprocess
here=Path(__file__).resolve().parent
def change(old,a,b):
    if old.count(a)!=1:raise ValueError(a)
    return old.replace(a,b)
def extend(d,out,mode,parts):
    q=(here/'query').read_text()
    q=change(q,'expiry|fixed|post)','expiry|fixed|post|repair)')
    q=change(q,' expiry|post|fixed)',' expiry|post|fixed|repair)')
    q=change(q,'echo "finished=',(here/'prolong.inc').read_text()+'echo "finished=')
    enter=(here/'enter.sh').read_text()
    if mode=='repair':
        from paired import use_payload
        enter,q=use_payload(d,out,parts,enter,q)
    for name,txt in [('enter.sh',enter),('query',q)]:
        subprocess.run(['sh','-n'],input=txt,text=True,check=True)
        (out/name).write_text(txt)
