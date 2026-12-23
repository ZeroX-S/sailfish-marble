#!/usr/bin/env python3
"""Replay only metadata, small files and signed-index digests. No CSD or device execution."""
from catalog import *
N='qt5-qtmultimedia-plugin-mediaservice-gstmediacapture'
def check_solve(t):
    parts=re.split(r'^solver=(\w+)\|rc=(\d+)\n',t,flags=re.M)
    need(len(parts)==10 and [(parts[i],parts[i+1]) for i in (1,4,7)]==[('single','1'),('full','2'),('complete','0')],'three independent test results')
    missing=[]
    for n in (3,6,9):
        a=parts[n]
        deps=re.findall(r'^\t([^ ]+) is needed by csd-1[.]0[.]35-1[.]47[.]1[.]jolla[.]aarch64$',a,re.M)
        need(a.count('error:')==(0 if n==9 else 1) and len(deps)==a.count(' is needed by '),'dependency report')
        need('47394f23: NOKEY' in a,'unresolved old package signature')
        missing.append(deps)
    need(missing==[['csd-content',N],[N],[]],'dependencies')
    need(once(t,'^phone_exit=(.+)$')=='0' and t.endswith('phone_exit=0\n'),'exit')
    expected=BOOT+'|lipstick=14607|pulse=14539|mce=335|sensorfwd=7872|screen=4'
    need(once(t,'^before=(.+)$')==once(t,'^after=(.+)$')==expected,'identity')
    for v in ['receipt: OK','replay.sh: OK','view_replay=pass|edited_production=0|explicit=20|fallback=2',
              'test_only=yes|launch=0|scripts=0|production_writes=0|headers=795|cleaned=yes',
              'input=csd-1.0.35-1.47.1.jolla.aarch64|1ca4f1b663c07243ed125fa4c1fe74a4343d13f7',
              'input=csd-content-default-0.2.0-1.2.1.jolla.noarch|859fe16edbed84929dd4d1f231fd907fab40a518',
              'input='+N+'-5.6.2+git35-1.14.1.jolla.aarch64|69f94d9cd0abec3b438a24fbd9c3d578bac0cd8c',
              'hook=postinstall','hook=preuninstall','hook=postuninstall','script_refs=setcap:0|oneshot:4',
              '/usr/lib64/qt5/plugins/mediaservice/libgstmediacapture.so']:
        need(t.splitlines().count(v)==1,v)
    for name in FILES:need(t.splitlines().count(name+': OK')==4,name)
    return missing
def negative(d,t):
    bad=0
    for row in t.splitlines():
        if not row.startswith(('minus=','merge=','fallback=','empty=','expected=','test_only=','input=','solver=','before=','after=','hook=','phone_exit=','view_replay=')):continue
        for tampered in (t.replace(row+'\n','',1),t.replace(row,row+'\n'+row,1)):
            try:
                check_solve(tampered)
                verify_view(d,tampered)
            except ValueError:bad+=1
            else:raise ValueError('accepted invalid '+row.split('=',1)[0])
    return bad
def result(d):
    pre=check(d/'features-before-20261219-120755.log','146ecb174612b002a55a951fa43aba7e7d950aaf190cc3a420fcb05e3a6795ff').decode()
    post=check(d/'features-final-20261219-121410.log','7c38e2ac6a0ad920627ee32f778101212677646a8261cf3ab851600740005733').decode()
    def shape(v):
        return [x for x in v.splitlines() if not re.match(r'^2026-|^screen=4\|battery=',x)]
    need(shape(pre)==shape(post.split('plugin_installed=')[0]) and pre.count('process=')==6,'after')
    need(post.count('.ko: OK')==6 and 'plugin_installed=0|private_paths=0|launcher_entry=0' in post and
        post.endswith('audio11=unchanged|boot='+BOOT+'\n') and 'socket=27:5340|failed=0' in post,'cleanup')
    need(pre.count('absent=csd')==4 and pre.count('config=/usr/share/csd/settings.d/')==3,'only hardware declarations')
    for name,h in FILES.items():need(h+'  /usr/share/csd/settings.d/'+name in pre,'SSU owners')
    need(packages(d)==json.loads(check(d/'selected.json','b068d5cb9a44a8e6b371f3f90479abde3f544dd2f17eecc926eb9047f63dc592')),'catalog')
    old=check(d/'trial1/trial.log','a4537d8a36736eea4bd61fdbfd43ebe2b9a7e67aed672d662a76517b31fd43cc').decode()
    need('solver=full|rc=2' in old and 'solver=complete' not in old and old.endswith('phone_exit=1\n'),'rejected trial')
    stage=d/'trial2'
    log=check(stage/'trial.log','2184cf4af5c48666da6af1a67e669f558c0458ff23d16733e3be5fe761795b76').decode()
    receipt=check(stage/'receipt','629660ee20a1ef5774436425c3d3d4ec1594bf87f915ae27389895999d43c69b')
    need((here/'trial.sh').read_text().replace('PIN  receipt',sha(receipt)+'  receipt')==(stage/'trial.sh').read_text(),'envelope')
    pins={p:h for h,p in (r.split() for r in receipt.decode().splitlines())}
    check(here/'replay.sh',pins['replay.sh'])
    check(stage/'settings.sha256',pins['settings.sha256'])
    for name,k in [('csd.rpm','csd'),('content.rpm','csd-content-default'),('plugin.rpm',N)]:
        need(pins[name]==packages(d)[k]['sha256'],name)
    declared=verify_view(d,log)
    need(declared==verify_view(d,old)==re.findall('^Feature_\\w+$',pre,re.M),'derived features')
    missing=check_solve(log)
    rows=detail(d)
    need(rows==json.loads((d/'cases.json').read_text()) and emit(rows)==(d/'CASES.md').read_text(),'table')
    lookup={r['test']:r for r in rows}
    need(all(r['action']=='hold' and r['reason'] for r in rows),'no activation')
    need({r['test'] for r in rows if r['ssu_default_only']}=={'Suspend','Reboot'},'default')
    need({r['test'] for r in rows if r['runin_if_enabled'] and not r['explicit']}=={'FrontBackCamera','FrontCameraReboot'},'runin')
    need(not any(lookup[k]['explicit'] for k in ('5G','LightSensor','Audio1Mic','Audio2Mic','DoubleTap','LED','FmRadio')),'unconfirmed')
    need(not match([['A','B']],{'A'}) and match([None,['A','B']],{'A'}) and not match([],{'A'}),'predicate')
    return dict(boot=BOOT,installed=False,launched=False,official_masks_known=False,official_runin_verified=False,
        official_factory_verified=False,tests_executed=0,release_accepted=False,
        physical_processes_unchanged=6,audio=11,explicit_features=20,reported_features=22,defaults=['Reboot','Suspend'],
        validated_view_rounds=2,removed_one_at_a_time=44,keys=3,official_catalog=len(rows),
        ordinary_feature_candidates=sum(t['explicit'] for t in rows),runin_feature_candidates=sum(t['runin_if_enabled'] for t in rows),
        auto_feature_candidates=sum(t['auto_if_enabled'] for t in rows),proprietary_inputs=2,header_count=795,
        missing_by_step=missing,package_signature_key_missing='47394f23',private_rpm_test=True,
        controls=negative(d,log))
if __name__=='__main__':
    d=Path(sys.argv[1]).resolve()
    print(json.dumps(result(d),indent=2,sort_keys=True))
