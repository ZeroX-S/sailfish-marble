"""Offline trial identity tests. No constructed sample is saved as live evidence."""
from runtime import *

def synthetic_early(boot):
    api=runpy.run_path(str(HERE.parent/'early-log/coverage.py'))
    rows=[f'boot={boot}|kernel={REL}|os=5.3.0.26',api['APP']+'  /run/marble-early-log/reader',
          api['UNIT']+'  /run/systemd/system/marble-early-log.service','service=successful|start=2900000|stop=95001000']
    for phase,begin,end,first,last,ts,te in [('begin',801000,810000,0,310,0,800100),('switch',2550000,2570000,190,500,700000,2500000),('follow',3000000,95000500,300,1800,800000,94500000)]:
        row=dict.fromkeys(api['FIELDS'],0)
        row.update(schema='marble-kmsg-1',boot=boot,phase=phase,begin_us=begin,until_us=end,first=first,last=last,
                   start_us=ts,last_us=te,records=last-first+1,kernel=last-first+1,version=int(phase=='begin'),board=int(phase=='begin'))
        rows.append('|'.join(f'{k}={v}' for k,v in row.items()))
    return '\n'.join(rows+['visible_samples=82','lit_samples=82','started_ms=3413','finished_ms=50023','end='+boot])+'\n'

def test(d):
    a=checked(d/'runtime-20261219-154755.log','03186c0009378ccee7ebaf9a05167e152f52a41e8e255472d9e20e5af2595e27').decode()
    p=checked(d/'progress-20261219-154756.log','8b5aa71e00e4b76681ffd81cbf6b1a33bfdab6c1787e2541ffb5065d812ff035').decode()
    s=checked(d/'shape-20261219-154829.log','f4d7c53457242f76f61c73d8f0436995c1beff172028bf347665881095c348db').decode()
    g=checked(d/'runtime-graphics-20261219-154944.log','4d538e5c1cd746a69fe733f20bc4b05696cb0762aa0cae32ad6f71a5dcc2f30f').decode()
    first,lib,mounts=tables(d)
    need(a.splitlines()==['boot='+OBSERVED+'|board=marble|os=5.3.0.26|kernel=7.2.8','args='+PROC_ORIG+'|dt='+DT_ORIG,
         'root=ext4|home_mounts=1','trial=absent|reason=wrong-kernel-or-root','end='+OBSERVED],'current root')
    need('container=1445|exe=/system/bin/init|comm=init' in s and 'MainPID=1417\n' in s and 'boot='+OBSERVED in s and
         'end='+OBSERVED in s and s.count('rpm=libhybris')==6 and 'ConditionResult=yes' in s,'current units')
    current=PROGRESS(p,OBSERVED,'1417')
    need(not current['ready'] and current['init_pid']==1445 and current['init_start_ticks']==1426 and
         current['pending_jobs']==[2]*4 and current['post_data_chains']==[[[90,1540,114,1561]]]*4 and
         current['boot_wait']==current['boot_errors']==current['health_wait']==15,'current progress')
    actual=graphics(g,OBSERVED,lib,'7.2.8')
    need(actual['role']=='old' and actual['pid']==14607 and actual['ticks']==4401 and actual['mapped']==9,'live renderer')
    try:parse(a,OBSERVED,first,mounts,rules(d))
    except ValueError:pass
    else:raise ValueError('old boot passed')
    # All following samples are synthetic. Never persist their raw lines.
    boot='00000000-0000-4000-a000-000000000009'
    held=[f'boot={boot}|board=marble|os=5.3.0.26|kernel={REL}',
          'args=1bb4524c9cefc27cf016fc46a020d76a64bb642d6ec0ef5cf771278e0c3b94ed|dt=8d4edc20c0a78cab851220cb146df0e1cb182abe03f7a7065ecabc2ab4948f0e',
          'root=overlay|home_mounts=0','protect=3|direct_mounts=0']
    held.extend(v+'  '+k for k,v in rules(d).items())
    held.extend(['slot=inactive|condition=false|invoked=0','host=1417|ticks=1416|android=1445|ticks=1426',*first])
    held.extend('view='+key+'|ro=1|inode=121:'+str(i+1)+'|hash='+h for i,(key,h) in enumerate(mounts.items()))
    def edge(at):
        return '\n'.join(held+['time='+at,'end='+boot])+'\n'
    new=g.replace(OBSERVED,boot).replace('kernel=7.2.8','kernel='+REL).replace(lib['old'][PLATFORM],lib['new'][PLATFORM])
    progress=p.replace(OBSERVED,boot)
    progress=re.sub(r'\|state=restarting\|pid=\d+',r'|state=|pid=',progress)
    progress=re.sub(r'^pending=.*\n','',progress,flags=re.M)
    progress=progress.replace('children=2|after_post_data=no','children=0|after_post_data=yes')
    progress=progress.replace('=15|boot_error=15|health_wait=15','=0|boot_error=0|health_wait=0')
    progress=progress.replace('marker=present|vendor=absent|system=absent','marker=absent|vendor=1000:1000:700|system=1000:1000:700')
    absent=progress
    progress=progress.replace('unit=health-hal-2-1|state=|pid=','unit=health-hal-2-1|state=running|pid=991')
    base=dict(before=edge('70194.00'),after=edge('70213.00'),renderer=new,progress=progress,early=synthetic_early(boot))
    good=evaluate(d,base,OBSERVED)
    need(good['trial_checks_passed'] and not good['release_approved'] and not good['physical_recovery_verified'],'positive control')
    miss=evaluate(d,{**base,'progress':absent},OBSERVED)
    need(miss['android_ready'] and not miss['health_observed'] and not miss['trial_checks_passed'],'silent provider')
    failures=0
    def deny(case,prev=OBSERVED):
        nonlocal failures
        try:result=evaluate(d,case,prev)
        except ValueError:failures+=1;return
        need(not result['trial_checks_passed'],'false success')
        failures+=1
    deny(base,boot)
    deny({**base,'before':a})
    deny({**base,'progress':absent})
    deny({**base,'progress':p.replace(OBSERVED,boot)})
    for name,src,dst in [
        ('after','70213','70200'),
        ('before','70194','70198'),('before','protect=3','protect=2'),('before','direct_mounts=0','direct_mounts=1'),
        ('after','slot=inactive','slot=active'),('before','invoked=0','invoked=1'),('after','condition=false','condition=true'),
        ('after','home_mounts=0','home_mounts=1'),('before','host=1417','host=1222'),('after','ticks=1426','ticks=1427'),
        ('before','root=overlay','root=ext4'),('before','ro=1','ro=0'),('after','inode=121:1|','inode=121:90|'),
        ('before','inode=121:1|','inode=121:2|'),('after','7.2.8-marble-hadk2','7.2.8'),
        ('renderer',lib['new'][PLATFORM],lib['old'][PLATFORM]),('renderer','mapped=1','mapped=0'),
        ('renderer','adreno=1','adreno=0'),('renderer',boot,OBSERVED),('early',boot,OBSERVED),
        ('early','ahb=0','ahb=1'),('early','lit_samples=82','lit_samples=80'),
        ('progress','health_wait=0','health_wait=1'),('progress','boot_error=0','boot_error=1'),
        ('progress','marker=absent','marker=present'),('progress','pid=991','pid=998')]:
        need(src in base[name],src)
        deny({**base,name:base[name].replace(src,dst,1)})
    for line in first+[k for k in held if k.startswith('view=')]:
        deny({**base,'after':base['after'].replace(line+'\n','')})
    return dict(boot=OBSERVED,live_candidate=False,live_graphics=actual,live_android_ready=current['ready'],
                android_pending=current['pending'],init_pid=current['init_pid'],init_ticks=current['init_start_ticks'],
                live_counts={k:current[k] for k in ('window_s','boot_wait','boot_errors','health_wait')},
                requested_rpms=len(first),expected_mounts=len(mounts),candidate_platformcommon=lib['new'][PLATFORM],
                changed_libraries_in_sample=1,lib_files=len(lib['new']),rejections=failures,positive_fixture_only=True,
                absent_provider_passed=False,actual_trial_checked=False,real_handoff=False,release_accepted=False)
if __name__=='__main__':
    print(json.dumps(test(Path(sys.argv[1]).absolute()),indent=2,sort_keys=True))
