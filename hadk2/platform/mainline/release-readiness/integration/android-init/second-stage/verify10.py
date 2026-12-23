#!/usr/bin/env python3
"""Validate v10 against the v9 controls, the actual loaded inode and both HIDL replies."""
from pathlib import Path
import sys,re,json
from proof import BOOT, need, one, exact, checked, sha, analyze, match_package, proof
from compat import PIN,HEADER,prepare
from policy10 import NEVRA,INPUT,OUTPUT,render,helpers,src
PKG=['8c7ff9db979f6faad4a63a28d3ad08e718492bdd27cbc9279650792fa69a25ca',
     '0e93288656ff1650f1e6f8ee6a6729aaf1c9ccdc097185b7fa5c04af3db944e8']
LOGS=['1441459bbfd84bfd39297959e635116feb2832c6490fa43fc3b054624e0f92d7',
      '350bf5f2da9d36cadac280726ece19944f35d4222e6a17793b9cf4239fa02779']
PROVIDER='/vendor/lib64/hw/android.hardware.health@2.0-impl-2.1-qti.so'
def package(d):
    base,rc=render(d)
    generated={'health':sha(rc),'files':{k:sha(v) for k,v in base.items()},'nevra':NEVRA}
    need(generated==json.loads(checked(d/'inputs10.json','aa7d7c353117ca031db9ce1b14831a904155408cf09e71f00affc7fbfcbf0a95')),'source')
    files={}
    for k,v in base.items():
        if k=='launch.spec':continue
        payload=None
        if k.startswith('policy/'):payload='/usr/share/marble-init-policy'
        if k.startswith('launch/'):payload='/usr/libexec/marble-policy-launch'
        if payload:
            path=payload+'/'+k.split('/',1)[1]
            for p in Path(path).parents:
                if str(p).startswith(payload):files[str(p)]=('40755','')
        else:path='/usr/lib/systemd/system/droid-hal-init.service.d/'+k
        files[path]=('100755' if k=='launch/select.sh' else '100644',sha(v))
    need(len([f for f in files.values() if f[1]])==58,'RPM file count')
    for i,pin in enumerate(PKG,1):
        r=d/f'pack{i}'
        raw=checked(r/'policy.rpm',PIN)
        match=checked(r/'build.log',pin).decode()
        exact(match,'boot='+BOOT,'end='+BOOT,'private_build_cleaned=yes|rc=0','exit=0','input_archive=verified','returned=policy.rpm',
              'package='+NEVRA+'|'+HEADER,'policy.rpm: digests OK','scriptlets=0|triggers=0|default_selection=original',
              'scope=packaging|cpu=0|caps=0|jobs=1|compiler=0|vmem_kib=160000',
              *re.findall(r'^Requires: (.+)$',base['launch.spec'].decode(),re.M))
        names=re.findall(r'^file=(\S+?)\|(\d+)\|(\w*)$',match,re.M)
        need(len(names)==len(files) and {k:(m,h) for k,m,h in names}==files,'package membership')
        tools,ext,inner=helpers(d)
        sums=checked(r/'inputs.sha256','1baa4d0a1a3004f493055c19b414d1af696f1ef5bd6a2c863e8de8037a897f4f')
        inputs={k:h for h,k in (row.split() for row in sums.decode().splitlines())}
        for k,v in base.items():need(checked(r/k,inputs['source/'+k])==v,'input '+k)
        for k,path in tools.items():checked(path,inputs[k])
        recipe=(src.parent/'harness/pack.sh').read_text().replace('hadk2.9','hadk2.10')
        need(checked(r/'inside.sh',inputs['inside.sh'])==inner.encode() and checked(r/'compile.sh',inputs['compile.sh'])==recipe.encode()
             and (r/'invoke.sh').read_text()==ext.replace('MANIFEST_PIN',sha(sums)),'packaging scope')
        need('warning:' not in match and 'error:' not in match and match.endswith('exit=0\n'),'packaging')
    return dict(nevra=NEVRA,sha256=PIN,bytes=len(raw),repeated=True,files=58,scriptlets=0,triggers=0,signed=False,
                rc=sha(rc),provider_included=False)
def evaluate(log,rule):
    result=analyze(log,'capacity',10,rule)
    exact(log,'policy_unpublished=1|owned=43','read_only=22|private_proc=1',
          'stage2=capacity|policy=10|files=42|checked_inputs=16','payload='+NEVRA+'|'+HEADER,
          'policy_published=1|inputs=217|mounts=42|owner=0:0:700|base_unchanged=1',
          'profile_cases=15|cmdline=fit|vendor=verified','rodata=26595:26635|outside=identical|old=40|new=40',
          'withdrawal_controls=3|temporary=restored','capacity_path=/sys/class/power_supply/qcom-battmgr-bat/capacity|inode=52023|sysfs_names=4',
          'synthesized=90fa6cb0cf39733673e0c1b27929cc51bb7dd8d95601cebb3e42e1bf286c9fa2|entries=42|roles=host-verified',
          PROVIDER+': OK')
    counts={'stage-owner':1,'sku':10,'health-input':5,'binder':1,'count':1,'occupied':1,'changed':4}
    rows=re.findall(r'^prepare_rejected=(.+)$',log,re.M)
    need(len(rows)==sum(counts.values()) and all(rows.count(k)==v for k,v in counts.items()),'admission and withdrawal cases')
    dev,inode=one(log,r'^capacity_mounted=(\d+):(\d+)\|readonly=1$')
    image='/run/'+result['run']+'/ram/try/view/run/marble-halium/hardware-policy/health-capacity.so: OK'
    for line in (image,'/run/marble-halium/root'+PROVIDER+': OK'):
        need(log.splitlines().count(line)==2 and log.index(line)<log.index('capacity_mounted=')<log.rindex(line),'input continuity')
    mapped=re.findall(r'^provider_segment=([rwxp-]+)\|device=([^|]+)\|inode=(\d+)\|file=(.+)$',log,re.M)
    need([m[0] for m in mapped]==['r--p','r-xp','r--p'] and
         all((device,n,path)==('00:%02x'%int(dev),inode,PROVIDER) for _,device,n,path in mapped),'loaded library')
    exact(log,'mapped_capacity='+inode+'|executable=1')
    need(all(q['summary_agrees'] for q in result['queries']),'disagreeing v10 summary')
    return {**result,'private_provider':dev+':'+inode,'controls':sum(counts.values()),'real_supply_changed':False}
def verify(d):
    basis=proof(d)
    package_info=package(d)
    runs=[];rejected=0
    for i,pin in enumerate(LOGS,1):
        root=d/f'cap{i+1}'
        s,bundle=prepare(d,str(i))
        match_package(root,s,bundle)
        text=checked(root/'run.log',pin).decode()
        rule=package_info['rc']
        runs.append(evaluate(text,rule))
        for item in ['profile_cases=15','actual=service','provider_segment=r-xp','mapped_capacity=', 'capacity_path=','read_only=22','sysfs_names=4',
            'ctl.interface_start','observed_registration=','prepare_rejected=sku','prepare_rejected=health-input','withdrawal_controls=3','outside=identical',
            'mounts=42','owned=43','0 retries','firmware_phase=complete','.batteryLevel = 100','probe=complete','marker=done|ok']:
            need(item in text,item)
            try:evaluate(text.replace(item,'spoiled',1),rule)
            except (ValueError,IndexError,KeyError):rejected+=1;continue
            raise ValueError('missed invalid test: '+item)
    need(runs[0]['run']!=runs[1]['run'] and runs[0]['end_s']<runs[1]['start_ticks']/100,'non-overlap')
    return dict(package=package_info,source=INPUT,overlay=OUTPUT,rodata_start=26595,rodata_end_exclusive=26635,
        scope='private Android 12.1 second-stage init, reduced actions',proof=BOOT,tests=runs,
        v9_seconds=[x['registration_observed_s'] for x in basis['tests'] if x['mode']=='health'],
        stock_rejected=2,readbacks=4,negative_controls=rejected,production_changed=False,boot_accepted=False,release_ready=False)
if __name__=='__main__':print(json.dumps(verify(Path(sys.argv[1]).resolve()),sort_keys=True,indent=2))
