#!/usr/bin/env python3
"""Verify real IPHB data delivery. No timer failure is counted as a wakeup."""
import hashlib,json,sys,re
from pathlib import Path
def require(x,s):
    if not x:raise ValueError(s)
def extract(s):
    def exactly(token):
        require(s.splitlines().count(token)==1,token)
    key=re.findall(r'^boot=([0-9a-f-]+)\|run=(marble-iphb[.]\w+)\|dsme=(\d+)$',s,re.M)
    require(len(key)==1,'boot binding')
    boot,run,pid=key[0]
    require(boot=='717ffe79-92d6-44ea-80ed-e52a7fd3abc7' and pid=='328','observed identity')
    exactly(f'peer=dsme-server|pid={pid}|uid=0|client_uid=100000')
    exactly('negative=invalid_window_rejected')
    exactly('suspend_before=0');exactly('suspend_after=0')
    exactly('socket_closed=1|rc=0');exactly('cleanup=0|display=4')
    exactly('passive=notified|resume=0')
    exactly(f'sailfish_test=ready|run={run}|scope=iphb-awake|messages=2|cancelled=1|passive=1|suspend_test=0')
    require('phone_probe_exit=0|' in s,'transport')
    times=re.findall(r'^window=(\d+)-(\d+)[|]cancel=(\d+)[|]elapsed_ms=(\d+)[|]sleep_delta=(-?\d+)[|]ready=(\d+)[|]events=(\d+)[|]resume=1$',s,re.M)
    require(len(times)==3,'three windows')
    elapsed=[]
    for entry,expected in zip(times,[(2,3,0),(1,2,1),(1,2,0)]):
        lo,hi,cancel,ms,sleep,ready,events=map(int,entry)
        require((lo,hi,cancel)==expected and abs(sleep)<=40,'clock mismatch')
        if cancel:require(not ready and not events and ms>=3350,'cancel leaked')
        else:require(ready==events==1 and lo*1000-25<=ms<=hi*1000+1200,'no service delivery')
        elapsed.append(ms)
    waits=re.findall(r'^server_waited=(\d+)[|]bytes=8$',s,re.M)
    require(waits==['3','2'],'missing replies')
    return dict(run=run,boot=boot,dsme=int(pid),poll_ms=elapsed,server_seconds=list(map(int,waits)),passive=1,cancelled=1)
def verify(d):
    require(hashlib.sha256((d/'probe1').read_bytes()).hexdigest()=='8d9c5883ad9c48f29c38efd5f899c0e4fff6aa26641c2f5782fa2f3ee66dee96','probe')
    require(hashlib.sha256((d/'iphb.tar.gz').read_bytes()).hexdigest()=='053232e0e052e9465d66707e9ebd4d78aef2a0934d1975a9c59c81f9cdd8c332','headers')
    require((d/'before.log').read_bytes()==(d/'last-status.log').read_bytes(),'changed timer or power state')
    before=(d/'before.log').read_text()
    for word in ('libiphb-1.2.8-1.5.4.jolla.aarch64','socket=/dev/shm/iphb','hctosys=1','device/power/wakeup=enabled','timed=14376','dsme-server=328'):require(word in before,word)
    require('audio11=preserved|top_legacy=Y|tdm_endpoint=2' in (d/'last-probe-preserved-audio11.log').read_text(),'audio')
    require('system_failed=0' in (d/'last-current.log').read_text(),'unit')
    require('08af9a87c6b459d57308d40cf68dfdcf13f8435c2bf0ad6e5fcd399a5b2d5f59' in (d/'last-after.log').read_text(),'package identity')
    logs=[(d/f'check{n}.log').read_text() for n in [2,3]]
    trials=[extract(log) for log in logs]
    require(trials[0]['run']!=trials[1]['run'],'duplicate')
    for bad in ['ready=1|events=1','server_waited=3','negative=invalid_window_rejected','cancel=1','passive=notified','suspend_after=0','socket_closed=1']:
        try:extract(logs[0].replace(bad,'missing',1))
        except ValueError:continue
        raise ValueError('accepted bad marker '+bad)
    return dict(physical=True,trials=trials,active_deliveries=4,negative_controls=7,
                status='awake-only',suspend_occurred=False,hadk_82_accepted=False)
if __name__=='__main__':print(json.dumps(verify(Path(sys.argv[1])),indent=2,sort_keys=True))
