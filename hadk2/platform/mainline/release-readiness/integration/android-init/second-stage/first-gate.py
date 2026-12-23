#!/usr/bin/env python3
"""Read an already captured v10 first-start trace. No acquisition or boot API."""
import sys,re,json,runpy
from pathlib import Path
from first10 import gate10,sha,need,evidence,trial,checked
from set10 import use
from runtime import identity
sys.path.insert(0,str(trial.parent/'first-boot'))
prior=runpy.run_path(str(trial.parent/'first-boot/witness.py'))
inspect=prior['parse']
def records(d,files,folder,old):
    traces={}
    for key in ('before','after','renderer','early','progress','jobs'):
        p=folder/(key+'.log')
        need(not p.is_symlink() and p.is_file() and 0<p.stat().st_size<58000,key)
        traces[key]=p.read_text()
    result=gate10.evaluate(d,files,traces,old)
    timeline=inspect(traces['jobs'],result['boot'])
    first=gate10.runtime.unique(r'time=(\d+[.]\d+)',traces['before'])
    need(timeline[-1]<float(first)*1e6,'startup jobs did not precede the observed session')
    result.update(first_start_tasks=9,mtp_group=True,membership_proves_transfer=False,physical_rollback=False)
    return result
def tests(d,table):
    proof=gate10.check(d,table,d/'first10/trial-witness.sh')
    boot='00000000-0000-4000-8000-000000000010'
    code=checked(d/'first10/job-reader.sh','7c6a47ab262c0a2249e8452e8b3516400199423d772653d146621d63013fc0b1')
    need(table[1]['/etc/marble-trial10'].encode() in code,'marker')
    lines=['first_run='+boot+'|mtp=1|alias=ready|hostname=set|pending=0|filecaps=2|repo_files=4',
           'job_unit=oneshot-root.service|start=100|exit=300|status=0',
           'job_unit=oneshot-root-late.service|start=400|exit=700|status=0']
    lines.extend('job_done=/etc/oneshot.d/0/'+k for k in prior['TASKS'][:-1])
    lines.extend(['job_done=/etc/oneshot.d/0/late/'+prior['LATE'],'jobs_end='+boot])
    good='\n'.join(lines)+'\n'
    need(inspect(good,boot)==[100,300,400,700],'first start fixture')
    tests=[good.replace(k,'invalid',1) for k in ['mtp=1','alias=ready','hostname=set','pending=0','filecaps=2','repo_files=4','jobs_end='+boot]+lines[3:-1]]
    tests.extend([good.replace('start=400','start=200'),good.replace('status=0','status=1'),good.replace(boot,'other',1)])
    tests.extend(['\n'.join(lines[:i]+lines[i+1:]) for i in range(len(lines))])
    for bad in tests:
        try:inspect(bad,boot)
        except (IndexError,ValueError):continue
        raise ValueError('accepted malformed job result')
    return {**proof,'jobs':9,'job_controls':len(tests),'jobs_reader_sha':sha(code)}
if __name__=='__main__':
    d=Path(sys.argv[1]).resolve()
    files=evidence(d,gate10.expected(d))
    if sys.argv[2:]==['--check']:report=tests(d,files)
    elif len(sys.argv)==5 and sys.argv[2]=='--evaluate':report=records(d,files,Path(sys.argv[3]).resolve(),identity(sys.argv[4]))
    else:raise ValueError('--check or --evaluate CAPTURE PREVIOUS_BOOT')
    print(json.dumps(report,indent=2,sort_keys=True))
    if sys.argv[2]=='--evaluate':sys.exit(0 if report['trial_checks_passed'] else 1)
