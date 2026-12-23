"""Offline evidence for the two package builds and hardware file trials."""
import json, re, sys
from joint import *
from recipe import tools, digests
from plan import CODEC
BUILDS=['a2ed75038149b9cb81b763bbe7d430dfb022d5dee5840f93cb2a5ed982d8ef09','04c1b46685c7558a7c993967cad590107faa3b86cc3c6328bd759c8411d3c8e9']
TRIALS=[('policy-trial1-20261219-091852.log','2f159a98f760f9918dbfeb63869d1861065db05d6f5409ee63e300fed7a481d7','3c94cc096d49a23b3246b4b75add8cdaa6ee768a96af44aca7476d98b11e8e7f'),
 ('policy-trial2-20261219-091925.log','fe90e9d679a1b99bf307d417f8a47b0956e0ef2cbf2f8bc5b07e194df7955a25',EXERCISE)]
NO='duplicate:occupied foreign:occupied source:inputs permissions:metadata missing:count symlink:file-type extra:count framework:extra raw-sensor:board codec:order binder:binder append:binder live:offline-only package:package late:candidate owned-file:occupied'.split()
CONFIG='b785532a802de89a701ed7705b69c188c4d7ca194dbae9cc97ff68fc547f7f9e'
def once(s,*lines):
    raw=s.splitlines()
    for line in lines:need(raw.count(line)==1,line)
def single(s,expr):
    matches=re.findall(expr,s,re.M)
    need(len(matches)==1,expr)
    return matches[0]
def build_check(s,files):
    once(s,'boot='+BOOT,'end='+BOOT,'production_pid=7872','final_pid=7872','inputs.sha256: OK',
        'input_archive=verified','scope=packaging|cpu=0|caps=0|jobs=1|compiler=0|vmem_kib=160000',
        'scriptlets=0|triggers=0|activation=0','returned=policy.rpm',RELEASE+'  policy.rpm',
        'private_build_cleaned=yes|rc=0','policy.rpm: digests OK','package='+NEVRA+'|'+HEADER,'exit=0',
        *re.findall(r'^Requires: (.+)$',(HERE/'init-policy.spec').read_text(),re.M))
    t=int(single(s,r'^before_temp=(\d+)$'))
    need(t<350 and int(single(s,r'^after_temp=(\d+)$'))<350,'temperature')
    once(s,'admission=idle|cpu=0|nice=19|bat_deci_c='+str(t))
    expect={}
    for f,b in files.items():
        absolute=NS+'/'+f
        expect[absolute]=('100644',sha(b))
        for p in Path(absolute).parents:
            if str(p).startswith(NS):expect[str(p)]=('40755','')
    entries=s.splitlines()
    need(sorted(line for line in entries if line.startswith('file='))==
        sorted(f'file={k}|{m}|{h}' for k,(m,h) in expect.items()),'exact package header and modes')
    need(s.endswith('exit=0\n') and 'warning:' not in s and 'error:' not in s,'packager exit')
def exercise(s,role,full=True):
    out='configuration=byte-identical|phase=after-graphics-sensors-codec-binder|board='+role
    a='stage=prepared|inputs=217|files=41|config=separate|activation=0'
    b='stage=reverted|files=41|base_unchanged=1'
    no=['refused='+n.replace(':','|reason=') for n in NO]
    lines=[out,a,'synthesized='+CONFIG+'|entries=41|roles=host-verified','parser=STOPPED|executed=0',*no[:2],b,*no[2:14]]
    if full:lines.extend([no[14],a,'synthetic_device_numbers=matched|major=508|characters_created=0',no[15],b])
    count=3 if full else 2
    lines.extend([a,b,'delivery=verified|root='+role+'|attempts='+str(count)+'|reverts='+str(count)+'|negative='+str(16 if full else 14)+'|scratch=removed|original=unchanged'])
    events=[ln for ln in s.splitlines() if ln.startswith(('configuration=','stage','synthesized=','parser=','refused=','delivery=','synthetic_device_numbers='))]
    need(events==lines,(role,'unexpected or missing delivery evidence'))
def procs(text):
    return re.findall(r'^process=[a-z_-]+\|pid=\d+\|start=\d+$',text,re.M)
def trials(d,body_hash):
    params=material(d)
    prior=d.parent/'android-init-20261219'
    conf=old(prior)[1][CONF]
    need(sha(conf+params['scope.conf'])==CONFIG,'synthesized LXC config')
    _,ext,inside=runner()
    code=(HERE/'pack.sh').read_bytes()
    rows={'source/policy/'+k:sha(v) for k,v in params.items()}
    rows.update({'source/init-policy.spec':sha((HERE/'init-policy.spec').read_bytes()),'compile.sh':sha(code),'inside.sh':sha(inside.encode())})
    for k,f in tools(d).items():rows[k]=sha(f.read_bytes())
    expected=manifest(rows)
    inv=(d/INV).read_text()
    refs=procs(inv)
    need(len(set(refs))==len(refs)==7,'prelaunch identity')
    for idx,pin in enumerate(BUILDS,1):
        sub=d/('build'+str(idx))
        checked(sub/'policy.rpm',RELEASE)
        for k,v in params.items():need((sub/'policy'/k).read_bytes()==v,k)
        need((sub/'inputs.sha256').read_bytes()==expected,'build input manifest')
        need((sub/'inside.sh').read_text()==inside and (sub/'invoke.sh').read_text()==ext.replace('MANIFEST_PIN',sha(expected)),'execution boundary')
        need((sub/'compile.sh').read_bytes()==code,'pack script')
        log=checked(sub/'build.log',pin).decode()
        build_check(log,params)
        size,elapsed=single((sub/'transfer.log').read_text(),r'^archive_bytes=(\d+)\|seconds=([\d.]+)\|rate_limit=1048576$')
        need(int(size)/float(elapsed)<=1048576,'pack pacing')
    runs=[]
    for n,(file,pin,script_hash) in enumerate(TRIALS,1):
        sub=d/('case'+str(n))
        s=checked(sub/file,pin).decode()
        body=checked(sub/'exercise.sh',script_hash)
        arc=checked(sub/'trial.tar',body_hash[n-1])
        need((HERE/'standalone.sh').read_text().replace('ARCHIVE_SHA',sha(arc))==(sub/'trial.sh').read_text(),'wrapper')
        with tarfile.open(fileobj=io.BytesIO(arc),mode='r:') as t:
            records={i.name:t.extractfile(i).read() for i in t if i.isfile()}
            need(len(records)==len(t.getmembers())==8,'archive')
        need(records.pop('SHA256SUMS')==digests(records),'trial contents')
        need(records.pop('exercise.sh')==body and sha(records.pop('policy.rpm'))==RELEASE,'policy identity')
        for path,blob in records.items():need(path.startswith('parts/') and sha(blob)==PIN[path[6:]],path)
        once(s,'isolation=cpu0|nice=19|net=lo|tmpfs_mib=16','payload='+NEVRA+'|'+HEADER,
             'cleanup=0|activated=0|host_config_changed=0','policy.rpm: digests OK')
        need((sub/'session.log').read_text()==s+'phone_probe_exit=0|log='+file+'\n','phone receipt')
        need(procs(s)==refs*2,'process change')
        for ln in ['boot='+BOOT+'|lxc=1445',BASE+'  '+CONF,PIN[BIN+'start-android']+'  /'+BIN+'start-android']:
            need(s.splitlines().count(ln)==2,ln)
        exercise(s,'board',n==2)
        runs.append(single(s,r'^run=(mbl-estage[.]\w{8})$'))
    need(len(set(runs))==2,'trial identity')
    return dict(boot=BOOT,nevra=NEVRA,sha256=RELEASE,header=HEADER,rpm_bytes=(d/'build1/policy.rpm').stat().st_size,
        payload_files=len(params),packaging_runs=2,cpu=0,nice=19,compilers=0,scriptlets=0,host_inputs=217,
        effective_sensor_override=1,files_assembled=41,config=CONFIG,standalone_runs=runs,
        standalone_preparations=5,standalone_reverts=5,standalone_rejections=[14,16],android_started=False,
        rpm_installed_on_live_system=False,real_boot=False,release_accepted=False)
def accepted(d):
    return trials(d,['57040643f423fd5c9cb62349e57719efc533ad36d84fb79b09bc8fb9db9960df','bf27b5836287bde9843a07b2e87a58d225af06bacaeca47699001c65f03f6ab7'])
if __name__=='__main__': print(json.dumps(accepted(Path(sys.argv[1]).resolve()),indent=2,sort_keys=True))
