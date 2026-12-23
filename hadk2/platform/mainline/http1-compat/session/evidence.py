"""Replay both HTTP trials, including the private daemon, peer, UID, PID and content."""
import json,os,re,sys,runpy
from pathlib import Path
from trial import render,here,built
from exercise import artifacts
from gateway import candidate
net=runpy.run_path(str(here.parents[1]/'wifi-control/tunnel/daemon/evidence.py'))
sha,need,exact,one=[net[k] for k in ('sha','need','exact','one')]

def application(text):
    uid,start=one(text,r'http_owner=(\d+)\|start=(\d+)\|cpu=0\|uid=100000\|caps=0\|soup3=loaded')
    exact(text,'policy=checked|files=3|alias=1|manager=1|lipstick=1|reload=0',
        'app_session='+uid+'|uid=100000|http1_env=1|library=3.8.0','endpoint=private|port=8082',
        'session_complete=1|transfers=2|negative=2',
        'http_contract=two-rounds|all_read=16777216|no_credentials=1|media=0')
    need(int(uid)>1 and int(start)>0,'client identity')
    checks=[];positions=[]
    for i in (1,3):
        expected=one(text,'anonymous='+str(i)+r'\|sha=([0-9a-f]{64})')
        ms,actual=one(text,'stream_get='+str(i)+r'\|pid='+uid+r'\|http=1.1\|status=200\|bytes=8388608\|ms=(\d+)\|sha=([0-9a-f]{64})')
        need(actual==expected and 3840<=int(ms)<11000,'application bytes or pacing')
        exact(text,f'server_get={i}|version=1.1|size=8388608',f'crossing={i}|bytes=6291456',
            f'withdrawn_get={i+1}|reason=unresolved|pid={uid}')
        positions.extend(text.index(k) for k in (f'crossing={i}|',f'stream_get={i}|',f'withdrawn_get={i+1}|'))
        checks.append(dict(index=i,sha=actual,ms=int(ms)))
    need(positions==sorted(positions) and len({x['sha'] for x in checks})==2,'reused reply or order')
    for k in ['anonymous','stream_get','server_get','withdrawn_get','crossing']:
        need(text.count('\n'+k+'=')==2,k)
    return dict(pid=int(uid),ticks=int(start),client_uid=100000,version='1.1',samples=checks,
                bytes=16777216,no_dns_after_disconnect=2)
def main(folder):
    d=folder.resolve()
    if d.name=='connmand-20261220':d=d.parent/'http-session-20261220'
    need(d.name=='http-session-20261220' and d.stat().st_mode&0o077==0,'private receipts')
    c=d.parent/'connmand-20261220'
    end=net['exit_state'](c)
    inputs={**artifacts(c,'link2'),'dual-fixed':candidate(c,'gateway2')}
    report=[];rejected=0
    for name,prefix in [('case1',64),('case3',73)]:
        cfg=dict(tag='gateway2',role='split-fixed',prefix=prefix,rounds=2,build='build1')
        parts=render(d,'gateway2','build1',prefix,inputs)
        log=net['evidence_files'](d/name,cfg,*parts)
        ph,exe=sha(parts[0]),sha(inputs['dual-fixed'])
        def evaluate(text):
            n=net['trial'](text,name,cfg,ph,exe,end,stream=True)
            return {**application(text),'network':n}
        report.append(evaluate(log))
        for key in ['policy=checked','http_owner=','app_session=','crossing=1','crossing=3','stream_get=1',
                'stream_get=3','anonymous=1','anonymous=3','withdrawn_get=2','withdrawn_get=4','server_get=1',
                'server_get=3','session_complete=','http_contract=','ipv6_present=1','prefix='+str(prefix),
                'resolver_state=down','reply_type=','critical=0','cleanup=0','scope6=split','phone_probe_exit=0']:
            need(key in log,'absent '+key)
            try:evaluate(log.replace(key,'removed-',1))
            except (ValueError,IndexError):rejected+=1
            else:raise ValueError('missing evidence accepted '+key)
    need(len({i['sha'] for a in report for i in a['samples']})==4 and
         report[0]['ticks']!=report[1]['ticks'],'independent runs')
    return dict(boot=net['BOOT'],application=report,feature='UX-06',application_sha256=sha(built(d,'build1')),
                transfers=4,bytes=sum(a['bytes'] for a in report),rejected=rejected,
                real_desktop_resume=False,http2_tested=False,tls_tested=False,external_endpoint=False,
                production_manager_updated=False,audio_candidate=11,release_accepted=False)
if __name__=='__main__':
    os.umask(0o077)
    print(json.dumps(main(Path(sys.argv[1])),sort_keys=True,indent=2))
