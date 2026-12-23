"""Replay only. Inspect both RPMs and a fresh namespace disposal and erase trial."""
from package import artifact, checked, need, sha, OUT, HERE, RPM, PKG, WORK
from pathlib import Path
import re, json, sys
BOOT='717ffe79-92d6-44ea-80ed-e52a7fd3abc7'
BASE='3ce93aee0b7116a56d90a830982937a2e79becea27d8f8797d9ad9524dc2e50e'
def validate(text):
    lines=text.splitlines()
    marker='boot='+BOOT+'|digest='+BASE
    position=[i for i,v in enumerate(lines) if v==marker]
    need(len(position)==2,'inventory boundaries')
    a,b=position
    need(a==3 and lines[a:a+13]==lines[b:-2] and len(lines)==b+15,'process snapshot')
    need(lines[a+1:a+8]==[f'process={pid}|start={ticks}' for pid,ticks in
        [(1445,1426),(1417,1416),(5874,2179),(14607,4401),(14539,4396),(335,301),(28900,7980384)]],'identity')
    need(lines[a+8:a+12]==[f'MainPID={pid}|NRestarts=0|ActiveState=active|' for pid in (1417,5874,335,28900)],'owners')
    need(lines[a+12]=='314e6bcf61478884d1c44b986c2a34cb44cb618abb506b1e5cc0b5f241671982  /run/marble-halium/android.conf','running config')
    steps=['artifact='+RPM+'|package='+PKG+'|system_actions=0']
    for mode,status in [('interruption',73),('normal',0)]:
        steps.append('verified='+mode+'|old=800|installed=801|unrelated=800|files=12|binds=7|parser=STOPPED|executions=0')
        if not status:steps.append('rollback=800|unbound=7|files=absent|sha='+BASE)
        steps.append(f'released={mode}|child={status}|mounts=0|files=0|original=equal')
    need(lines[a+13:b]==steps,'order')
    need(lines[-2]=='end='+BOOT+'|private=removed' and re.fullmatch('phone_probe_exit=0[|]log=policy-ns-[0-9]{8}-[0-9]{6}[.]log',lines[-1]),'bounded exit')
    return lines[a:b]
def result():
    p=artifact(OUT/'build1')
    q=artifact(OUT/'build2')
    need(p.read_bytes()==q.read_bytes(),'repeatability')
    checked(HERE/'trial.sh','7905a6aa00ac4f702188ec3eaa80655a300f3577c64f2d8b0a409fa614a0850e')
    report=checked(OUT/'isolated1.log','476752545a61777045abe93830b580282873fecbfa3d90a0525a51d309b4129c').decode()
    rows=validate(report)
    for row in [*rows,report.splitlines()[-1]]:
        try:validate(report.replace(row,'missing',1))
        except ValueError:continue
        raise ValueError('missing row accepted '+row)
    need('leftover_mounts=1' in (OUT/'before.log').read_text() and
         'temporary_rollback=verified|headers=800|sha='+BASE in checked(OUT/'repair.log','277e888a79f78babcc912f2d27944e39c589a3efd01fafcdd4dfc824b037184b').decode(),'prior failed test')
    after=(OUT/'boundary.log').read_bytes()
    need(b'leftover_mounts=0\n' in after and after.endswith((WORK/'tunnel-20261220/next-readonly.log').read_bytes()),'post-repair state')
    return dict(run='20261220-android-init-policy-rpm',boot=BOOT,nevra=PKG.split('|')[0],header=PKG.split('|')[1],
        rpm_sha256=RPM,rpm_bytes=p.stat().st_size,identical_builds=2,scriptless=True,triggers=0,
        candidate_files=7,stored_files=12,installed_to_private_db=True,installed_headers=801,old_headers=800,
        rollback_headers=800,host_digest=BASE,prior_failed_trial_cleaned=True,interrupted_child_exit=73,
        remaining_mounts=0,namespace_trials=2,processes_verified=7,service_restarts_observed=0,
        production_root_unchanged=True,negative_cases=len(rows)+1,physical_boot=False,production_install=False,
        executed_init=False,flash=False,audio_candidate=11,release_accepted=False)
if __name__=='__main__':
    if len(sys.argv)>1:need(len(sys.argv)==2 and Path(sys.argv[1]).resolve()==HERE,'script directory')
    print(json.dumps(result(),indent=2,sort_keys=True))
