#!/usr/bin/env python3
"""Validate the two isolated ARM64 builds, four passes and both hardware captures."""
from board import BOOT,PROBES,read_phone,exact,one
from derive import *
from model import inputs,scripts
RUNS=[('run1-session.log','289ddb6d60d343525c95044646ae0d8b3ec23c7076eabd025bde8d0a4e97026a'),
      ('model2-session.log','cd72bf3beb62f231e1ee5df51ba8ee3f321b12118553f897180c8d058d1cea88')]
ELF='6eaeab7abbe21e1c721e6859689933569231450bbaac919159cbf1714de9c163'
MANIFEST='2bc389ca4dedc9b4cf9f6d352e388a2f6c3d809d80e47de64f73c6fa804054be'
def replay(s):
    exact(s,'boot='+BOOT,'production_pid=7872','final_pid=7872','end='+BOOT,
          'inputs.sha256: OK','input_archive=verified','returned=lifecycle',ELF+'  lifecycle',
          'scope=watchdog-model|jobs=1|cpu=0|units=1|vmem_kib=155648|caps=0|device_nodes=4',
          'binary=checked|direct_privileged_calls=0|device_access_imports=0','private_build_cleaned=yes|rc=0',
          'exit=0','13.5.0','pass=1','pass=2')
    need(s.endswith('exit=0\n') and not re.search(r'warning:|error:|assertion .* failed',s,re.I),'clean exit')
    need(one(s,r'^\s*Machine:\s+(\w+)$')=='AArch64','arch')
    need(int(one(s,r'^admission=idle\|cpu=0\|nice=19\|bat_deci_c=(\d+)$'))<350,'thermal')
    need(all(int(one(s,'^'+field+r'_temp=(\d+)$'))<350 for field in ('before','after')),'thermal end')
    lines=s.split('\npass=1\n')
    need(len(lines)==2,'first marker')
    trace,sep,_=lines[1].partition('\nreturned=lifecycle\n')
    need(sep and trace.count('pass=2\n')==1,'second marker')
    results=[]
    for part in trace.split('\npass=2\n'):
        rows=part.splitlines()
        need(len(rows)==16 and rows[0]=='discovery=648|stock_kept=8|updated_kept=16|unmatched_kept=0|reported_errors=32|cached_reads=3888','discovery')
        expected=[]
        for version in ('baseline','candidate'):
            for op in range(1,5):
                rc=-5 if version=='candidate' or op==4 else 0
                expected.append(f'fault={version}|op={op}|rc={rc}|armed_model={int(op in (1,4))}')
        need(rows[1:9]==expected,'fault handling')
        for i,record in enumerate(rows[9:15]):
            hit=re.fullmatch(r'cycle=(baseline|candidate)\|alias=([012])\|period_s=20\|rounds=(\d+)\|armed_model=([01])\|pings=(\d+)\|misses=(\d+)',record)
            need(hit,record)
            role=hit[1];alias,rounds,armed,pings,misses=map(int,hit.groups()[1:])
            need(alias==i//2 and role==('baseline','candidate')[i%2],'cycle order')
            need((rounds,armed,pings,misses)==((64,1,130,0) if role=='candidate' else (1,0,2,2)),'unexpected evidence')
            results.append((role,rounds,pings,misses))
        need(rows[-1]=='fixture=complete|io=memory|real_devices=0|firmware_calls=0|physical_suspend=0','scope')
    return results
def run(d):
    evidence=json.loads((d/'hardware.json').read_text())
    need(evidence['boot']==BOOT and not evidence['hardware_pass'] and not evidence['runtime_uid_known'],'hardware scope')
    for name,pin in PROBES.items():read_phone(verified(d/name,pin).decode())
    need(json.loads((d/'patches.json').read_text())==inspect(d),'patch verification')
    source=inputs(d)
    ext,inner=scripts()
    outcomes=[];failures=0;elapsed=[]
    for idx,(session,pin) in enumerate(RUNS,1):
        base=d/f'run{idx}'
        saved=verified(base/'build.log',pin).decode()
        b=verified(base/'lifecycle',ELF)
        need(b[:6]==b'\x7fELF\x02\x01' and b[18:20]==b'\xb7\x00','AArch64 ELF')
        need((base/'invoke.sh').read_text()==ext.replace('MANIFEST_PIN',MANIFEST) and (base/'inside.sh').read_text()==inner,'builder boundary')
        table={l[66:]:l[:64] for l in verified(base/'inputs.sha256',MANIFEST).decode().splitlines()}
        need(len(table)==21 and sum(k.startswith('tools/') for k in table)==11,'tool inputs')
        for name,obj in source.items():
            need(verified(base/name,table['source/'+name])==obj,name)
        need(verified(base/'compile.sh',table['compile.sh'])==(here/'model-build.sh').read_bytes(),'build command')
        verified(base/'inside.sh',table['inside.sh'])
        pacing=(base/'transfer.log').read_text()
        amount,seconds=one(pacing,r'^archive_bytes=(\d+)\|seconds=([\d.]+)\|rate_limit=1048576$')
        need(int(amount)==50421760 and int(amount)/float(seconds)<1048576,'transfer')
        elapsed.append(float(seconds))
        need((d/session).read_text()==pacing+saved+'\n','independent build session')
        outcomes.extend(replay(saved))
        rejects=['input_archive=verified','boot='+BOOT,'direct_privileged_calls=0','device_access_imports=0',
            'firmware_calls=0','private_build_cleaned=yes','after_temp=','end='+BOOT,'pass=1','pass=2',
            'period_s=20','baseline|op=1','candidate|op=2','rc=-5','rounds=64','pings=130','misses=0',
            'alias=0','alias=1','alias=2','unmatched_kept=0','reported_errors=32','cached_reads=3888',ELF]
        for word in rejects:
            need(word in saved,word)
            try:replay(saved.replace(word,'REJECTED',1))
            except ValueError:failures+=1
            else:raise ValueError('bad log accepted: '+word)
    def total(role,col):
        return sum(row[col] for row in outcomes if row[0]==role)
    return dict(boot=BOOT,builds=len(RUNS),model_passes=len(outcomes)//6,negative_evidence_tests=failures,
        compiler_jobs=1,cpu=0,nice=19,transfer_seconds=elapsed,executable_sha256=ELF,
        discovery_cases_per_pass=648,firmware_uid_matches_tested=['gunyah','qualcomm'],
        candidate_cycles=total('candidate',1),candidate_pings=total('candidate',2),candidate_misses=total('candidate',3),
        baseline_cycles=total('baseline',1),baseline_misses=total('baseline',3),firmware_calls=0,dsme_real_kick=False,
        live_runs=evidence['live_probes'],registered_devices=evidence['registered_devices'],dsme_watchdogs=evidence['dsme_fds'],
        source_patches=len(FILES),patches_reversible=True,physical_watchdog_armed=False,physical_suspend=False,
        full_kernel_built=False,release_accepted=False,audio_candidate=evidence['audio_candidate'])
if __name__=='__main__':print(json.dumps(run(Path(sys.argv[1]).resolve()),indent=2,sort_keys=True))
