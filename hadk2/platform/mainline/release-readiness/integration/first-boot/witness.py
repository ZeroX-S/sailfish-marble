"""Add first-run conditions to the earlier two-boundary trial reader.
Parses local logs only. No transport operations or device changes.
"""
from first_profile import *
import activation as prior
from runtime import evaluate as standard
from runtime import identity
import re
from rpmfiles import files as rpm_files
from sources import HERE, LATE, TASKS, TARGET
def assets(d):
    prev=source(d)
    meta=checked(d/'candidate/recipe.json',sha((d/'candidate.json').read_bytes()))
    revision=json.loads(meta)
    files=prior.installed(prev)
    need(len(files)==92 and files[START]['sha256']==revision['old_start'],'prior table')
    original=prior.rows(files)
    files[START]=dict(sha256=revision['new_start'],mode='755',bytes=revision['start_bytes'])
    actual=read(d)
    _,_,_,r=build.catalog(prev)
    for p,v in actual['safeguards'].items():
        if p==START:continue
        if not (p.startswith(TARGET) or p in ['/usr/bin/oneshot','/usr/bin/groupadd-user','/usr/bin/timed','/usr/sbin/mms-engine']):continue
        need(p not in files,'duplicate')
        name=v['name']
        t=read_package(prev.parent,r[name])
        length,=[size for path,size in zip([rec[0] for rec in rpm_files(t)],t(1028),strict=True) if path==p]
        files[p]=dict(sha256=v['sha256'],mode=f"{v['mode']:o}",bytes=length)
    script=edit((prev/'trial-witness.sh').read_text(),original,prior.rows(files))
    return files,script
def parse(data,boot):
    lines=data.splitlines()
    need(lines and lines[0]=='first_run='+identity(boot)+'|mtp=1|alias=ready|hostname=set|pending=0|filecaps=2|repo_files=4','job summary')
    need(lines[-1]=='jobs_end='+boot and len(lines)==13,'two units and nine jobs')
    values=[]
    for name,row in zip(('oneshot-root.service','oneshot-root-late.service'),lines[1:3],strict=True):
        m=re.fullmatch(r'job_unit='+re.escape(name)+r'\|start=([1-9]\d*)\|exit=([1-9]\d*)\|status=0',row)
        need(m,'service result')
        values+=list(map(int,m.groups()))
    need(all(a<b for a,b in zip(values,values[1:])),'job clock order')
    directory='job_done=/etc/oneshot.d/0/'
    need(lines[3:-1]==[directory+k for k in TASKS[:-1]]+[directory+'late/'+LATE],'jobs missing or out of order')
    return values
def evaluate(d,folder,previous):
    table,_=assets(d)
    records={}
    for key in ['before','after','progress','renderer','early','jobs']:
        f=folder/(key+'.log')
        need(f.is_file() and not f.is_symlink() and 0<f.stat().st_size<54000,key)
        content=f.read_text()
        records[key]=prior.extract(table,content) if key in ('before','after') else content
    tasks=records.pop('jobs')
    data=standard(source(d).parent/'paired-trial-20261219',records,previous)
    times=parse(tasks,data['boot'])
    first=float(re.findall(r'^time=([0-9.]+)$',records['before'],re.M)[0])
    need(times[-1]<first*1000000,'first-run after startup')
    data.update(verified_files=len(table),root_jobs=9,mtp_member=True,trial_release_approved=False)
    return data

def test(d):
    table,s=assets(d)
    subprocess.run(['sh','-n'],input=s.encode(),check=True,timeout=3)
    need((d/'runtime-witness.sh').read_text()==s,'collector')
    b='00000000-0000-4000-a000-000000000028'
    lines=['first_run='+b+'|mtp=1|alias=ready|hostname=set|pending=0|filecaps=2|repo_files=4',
           'job_unit=oneshot-root.service|start=100|exit=300|status=0',
           'job_unit=oneshot-root-late.service|start=400|exit=700|status=0']
    lines.extend('job_done=/etc/oneshot.d/0/'+k for k in TASKS[:-1])
    lines.extend(['job_done=/etc/oneshot.d/0/late/'+LATE,'jobs_end='+b])
    sample='\n'.join(lines)+'\n'
    need(parse(sample,b)==[100,300,400,700],'fixture')
    cases=[sample.replace(k,'bad',1) for k in ['mtp=1','alias=ready','hostname=set','pending=0','filecaps=2','repo_files=4','jobs_end='+b]+lines[3:-1]]
    cases.extend([sample.replace('start=400','start=200'),sample.replace('status=0','status=1'),sample.replace(b,LIVE,1)])
    cases.extend(['\n'.join(lines[:i]+lines[i+1:]) for i in range(len(lines))])
    for bad in cases:
        try:parse(bad,b)
        except (ValueError,IndexError):continue
        raise ValueError('invalid job record passed')
    return dict(file_count=len(table),jobs=9,negative_tests=len(cases),test_only=True,
                collector=sha(s.encode()),job_reader=sha((HERE/'condition.sh').read_bytes()),trial_started=False)
if __name__=='__main__':
    d=Path(sys.argv[2]).absolute()
    if sys.argv[1]=='--emit':print(assets(d)[1],end='')
    elif sys.argv[1]=='--check':print(json.dumps(test(d),indent=2,sort_keys=True))
    elif sys.argv[1]=='--read' and len(sys.argv)==5:
        r=evaluate(d,Path(sys.argv[3]).absolute(),sys.argv[4])
        print(json.dumps(r,sort_keys=True,indent=2));sys.exit(0 if r['trial_checks_passed'] else 1)
    else:sys.exit('--emit DIR, --check DIR or --read DIR LOGDIR PREVIOUS')
