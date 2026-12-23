#!/usr/bin/env python3
"""Offline enablement evidence check. The collector never invokes Health or reboots."""
from pathlib import Path
import re,sys,runpy,json,subprocess,os
from full10 import CH,QTI,QH,HELLO,here
from set10 import use,need,edit,sha,checked,material,ID,OLD,NEW,original,trial
from transaction import control
from volatile import overlay
import activation
import runtime
SOURCE='796250c1cec7a339f38918dccc36b7e7c6dec0f7e7164dc5f26ac5d823fe8d08'
def expected(d):
    paired=d.parent/'paired-trial-20261219'
    full,meta=control(d)
    outputs=overlay(d)
    need(all(checked(d/'storage10'/k,sha(v))==v for k,v in outputs.items()),'overlay')
    st=json.loads(outputs['storage.json'])
    files=dict(st['published'])
    for k,(m,b) in full.items():
        if k in (material.HOLD,ID,'/etc/fstab'):continue
        if k in files:
            need(st['changed'][k]['sha256']==sha(b),'base digest '+k)
        else:files[k]=dict(sha256=sha(b),bytes=len(b),mode='%o'%m)
    need(len(files)==92 and sum(k.endswith('.ko') and '/marble-native-aw88263s/' in k for k in files)==6,'artifact coverage')
    requirements={ID:sha(full[ID][1]),'/run/marble-trial/selected':sha(outputs['selected']),
        '/etc/fstab':sha(full['/etc/fstab'][1]),material.HOLD:sha(full[material.HOLD][1])}
    versions,libs,v9=runtime.tables(paired)
    name='rpm=adaptation-marble-init-policy-0.1-1.hadk2.'
    versions[1]=edit(versions[1],name+'9.aarch64|'+OLD,name+'10.aarch64|'+NEW)
    mounted={k:h for h,k in (x.split() for x in checked(d/'pack1/policy/candidate.sha256',CH).decode().splitlines())}
    need(list(mounted)==list(v9) and [k for k in mounted if mounted[k]!=v9[k]]==[HELLO],'only changed RC')
    mounted[QTI]=QH
    return files,requirements,versions,libs,mounted
def script(d,tables):
    with use(activation,installed=lambda _:tables[0]):s=activation.generate(original(d))
    s=s.replace('marble-trial9','marble-trial10')
    s=edit(s,runtime.CANDIDATE,CH)
    block=(here/'observe-provider.inc').read_text()
    need(block.count('CAPACITY_SHA')==3,'capacity file')
    block=block.replace('CAPACITY_SHA',QH).replace('SOURCE_SHA',SOURCE)
    anchor='[ "$(cat /run/marble-trial/storage-boot)" = '
    s=edit(s,anchor,block+'\n'+anchor)
    need('blockdev --getro' in s and 'lshal' not in s and 'ctl.interface_start' not in s and 'setprop ' not in s,'read-only gate')
    subprocess.run(['sh','-n'],input=s.encode(),check=True)
    return s
def split(text,tables):
    files,req,rpms,libs,mounts=tables
    trace=activation.extract(files,text)
    line=runtime.unique(r'(capacity_provider=.+)',trace)
    pid,host,start,id,binder=runtime.rx(r'capacity_provider=([1-9]\d*)\|host=([1-9]\d*)\|start=([1-9]\d*)\|uid=1000\|image=([1-9]\d*:[1-9]\d*)\|hwbinder=([1-9]\d*:[1-9]\d*)\|link=direct\|sku=marble:ukee',line)
    need(int(pid)>1 and int(host)>1 and id!=binder and trace.splitlines()[-3]==line,'provider line')
    trimmed=edit(trace,line+'\n','')
    return trimmed,(pid,host,start,id,binder)
def evaluate(d,tables,records,previous):
    items=dict(records)
    files,req,rpms,libs,mounts=tables
    first=None
    for label in ('before','after'):
        raw,instance=split(records[label],tables)
        identity,when=runtime.parse(raw,previous,rpms,mounts,req)
        pid,host,start,node,binder=instance
        need(host not in (identity[1],identity[3]) and int(start)>int(identity[4]) and int(start)/100<=when,'process owner or lifetime')
        need(identity[5][QTI]==node and binder not in identity[5].values(),'image or device mismatch')
        if first is None:first=instance
        need(first==instance,'provider restarted')
        items[label]=raw
    need(re.findall(r'^unit=health-hal-2-1\|state=running\|pid=(\d+)$',items['progress'],re.M)==[first[0]]*4,'Health mismatch')
    with use(runtime,tables=lambda _:(rpms,libs,mounts),rules=lambda _:req):
        result=runtime.evaluate(d,items,previous)
    result.update(verified_twice=True,files=len(files),confirmed_health_process=True,system_approved=False)
    return result
def check(d,tables,path=None):
    files,req,rpms,libs,mounts=tables
    code=script(d,tables)
    need((path or (d/'trial-witness10.sh')).read_text()==code,'published verifier')
    old=material.OBSERVED
    boot='00000000-0000-4000-a000-000000000010'
    # Synthetic validation only. Never write fixture output as device evidence.
    fixture=runpy.run_path(str(trial/'test-runtime.py'))
    p=d.parent/'paired-trial-20261219'
    pre=[f'boot={boot}|board=marble|os=5.3.0.26|kernel={runtime.REL}',
         'args=1bb4524c9cefc27cf016fc46a020d76a64bb642d6ec0ef5cf771278e0c3b94ed|dt=8d4edc20c0a78cab851220cb146df0e1cb182abe03f7a7065ecabc2ab4948f0e',
         'root=overlay|home_mounts=0','protect=3|direct_mounts=0']
    pre.extend(v+'  '+k for k,v in req.items())
    pre.extend(['slot=inactive|condition=false|invoked=0','host=1417|ticks=1416|android=1445|ticks=1426',*rpms])
    pre.extend('view='+k+'|ro=1|inode=121:'+str(i+1)+'|hash='+h for i,(k,h) in enumerate(mounts.items()))
    pre.extend(['capacity_provider=991|host=998|start=2000|uid=1000|image=121:42|hwbinder=44:8|link=direct|sku=marble:ukee',
                'trial_storage='+boot+'|selected=1|legacy_ready=0|owned_by_trial=1'])
    pre.extend('artifact='+p+'|digest='+v['sha256']+'|size_mode='+str(v['bytes'])+':'+v['mode'] for p,v in sorted(files.items()))
    def edge(t):return '\n'.join(pre+['time='+t,'end='+boot])+'\n'
    progress=checked(p/'progress-20261219-154756.log','8b5aa71e00e4b76681ffd81cbf6b1a33bfdab6c1787e2541ffb5065d812ff035').decode().replace(old,boot)
    progress=re.sub(r'\|state=restarting\|pid=\d+',r'|state=|pid=',progress)
    progress=re.sub(r'^pending=.*\n','',progress,flags=re.M)
    progress=progress.replace('children=2|after_post_data=no','children=0|after_post_data=yes')
    progress=progress.replace('=15|boot_error=15|health_wait=15','=0|boot_error=0|health_wait=0')
    progress=progress.replace('marker=present|vendor=absent|system=absent','marker=absent|vendor=1000:1000:700|system=1000:1000:700')
    progress=progress.replace('unit=health-hal-2-1|state=|pid=', 'unit=health-hal-2-1|state=running|pid=991')
    g=checked(p/'runtime-graphics-20261219-154944.log','4d538e5c1cd746a69fe733f20bc4b05696cb0762aa0cae32ad6f71a5dcc2f30f').decode()
    g=g.replace(old,boot).replace('kernel=7.2.8','kernel='+runtime.REL).replace(libs['old'][runtime.PLATFORM],libs['new'][runtime.PLATFORM])
    example=dict(before=edge('70194.00'),after=edge('70213.00'),renderer=g,progress=progress,early=fixture['synthetic_early'](boot))
    result=evaluate(d,tables,example,old)
    need(result['trial_checks_passed'] and not result['health_api_tested'] and not result['release_approved'] and result['mounts']==42,'positive')
    tests=[]
    for label in ['before','after']:
        for line in pre:tests.append((label,line+'\n',''))
    tests.extend([('before',QH,SOURCE),('before','sku=marble:ukee','sku=other:ukee'),('before','|host=998','|host=1445'),
        ('after','|start=2000','|start=2001'),('before','|image=121:42','|image=121:41'),('after','|hwbinder=44:8','|hwbinder=44:7'),
        ('before','condition=false','condition=true'),('progress','|pid=991','|pid=992'),('progress','health_wait=0','health_wait=1'),
        ('before','direct_mounts=0','direct_mounts=1'),('after','home_mounts=0','home_mounts=1'),
        ('after','70213.00','70195.00'),('early','ahb=0','ahb=1'),('renderer','adreno=1','adreno=0')])
    for name,k,new in tests:
        need(k in example[name],k)
        try:resp=evaluate(d,tables,{**example,name:example[name].replace(k,new,1)},old)
        except (ValueError,IndexError,KeyError):continue
        need(not resp['trial_checks_passed'],'unrejected '+k)
    return dict(negative_tests=len(tests),fixture_only=True,trial_boot_accepted=False,approves_system=False,
                checks_per_boundary=dict(installed=len(files),mounts=len(mounts),rpms=len(rpms),health_identity=1),witness_sha=sha(code.encode()))
if __name__=='__main__':
    d=Path(sys.argv[2]).resolve()
    tables=expected(d)
    if sys.argv[1]=='--emit':print(script(d,tables),end='')
    elif sys.argv[1]=='--check':print(json.dumps(check(d,tables),sort_keys=True,indent=2))
    elif sys.argv[1]=='--evaluate' and len(sys.argv)==5:
        records={}
        for tag in ('before','after','progress','early','renderer'):
            f=Path(sys.argv[3])/(tag+'.log')
            need(not f.is_symlink() and f.is_file() and f.stat().st_size<58000,'input')
            records[tag]=f.read_text()
        result=evaluate(d,tables,records,sys.argv[4])
        print(json.dumps(result,indent=2,sort_keys=True))
        sys.exit(0 if result['trial_checks_passed'] else 1)
    else:raise ValueError('mode')
