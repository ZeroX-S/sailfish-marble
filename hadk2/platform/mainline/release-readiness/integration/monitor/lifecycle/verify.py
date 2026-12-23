#!/usr/bin/env python3
"""Private memory fixtures and live temperatures are deliberately distinct."""
import hashlib,sys,re,json
from pathlib import Path
from prepare import build

boot='717ffe79-92d6-44ea-80ed-e52a7fd3abc7'
signals={'low':['warning','critical','warning','unknown','normal'],'pressure':['warning','normal'],'mixed':['warning','critical','warning','normal']}
fixtures={'low':[('20000','0.00','0.00'),('45000','0.00','0.00'),('75000','0.00','0.00'),('bad','0.00','0.00'),('450000','0.00','0.00')],
          'pressure':[('750000','60.00','29.00'),('450000','0.00','0.00')],
          'mixed':[('70000','8.00','5.00'),('85000','0.00','0.00'),('450000','0.00','0.00')]}
def require(ok,msg):
    if not ok:raise ValueError(str(msg))
def exact(s,*expected):
    for line in expected:require(s.splitlines().count(line)==1,line)
def analyze(s):
    for item in ('boot='+boot,'mce=335','dsme-server=328','sensorfwd=7872','lipstick=14607','pulseaudio=14539',
                 'usb_moded=994','MainPID=8789','NRestarts=0','dbus=27:71','memory=s "unknown"','failures=0',
                 'core_temperature=i -9999','estimate_surface_temperature=i -9999','battery_temperature=i -9999','psi_fs=proc'):
        require(s.splitlines().count(item)==2,item)
    exact(s,'/usr/lib64/mce/modules/marble-mempsi.so: OK','/usr/lib64/dsme/marble-thermal.so: OK',
          '/usr/libexec/marble-official/mce/mce: OK','/usr/sbin/dsme-server: OK','drop: OK','enter.sh: OK','query: OK',
          'monitor_test=completed|private=3|real_pressure=0|live_changes=0','cleanup=0')
    require(re.fullmatch(r'phone_probe_exit=0\|log=mon-probe\d+-\d+-\d+.log',s.splitlines()[-1]),'exit')
    items=re.findall(r'^scope=ram\|mode=(\w+)\|cpu_zones=13\|thermal=real-readonly\|psi=fixture\|mem=fixture\n(.*?)^phase=\1\|completed=1$',s,re.S|re.M)
    require([k for k,_ in items]==list(signals),'missing phase')
    results={}
    for kind,part in items:
        values=re.findall(r'^level='+kind+r'\|value=(\w+)\|t=([\d.]+)$',part,re.M)
        observed=re.findall(r'^signal=member=sig_memory_level_ind\|value="(\w+)"$',part,re.M)
        require([v for v,t in values]==observed==signals[kind],'notification mismatch '+kind)
        change=re.findall(r'^fixture='+kind+r'\|available=([^|]+)\|some=([^|]+)\|full=([^|]+)\|t=([\d.]+)$',part,re.M)
        require([r[:3] for r in change]==fixtures[kind],kind+' fixture')
        require([float(t) for v,t in values]==sorted(set(float(t) for v,t in values)),kind+' order')
        if 'critical' in observed:
            require(2<=float(values[1][1])-float(change[0][3])<6.9,kind+' persistence')
        if kind!='mixed':
            expected='critical' if kind=='low' else 'warning'
            match=re.search('^held='+kind+r'\|value='+expected+r'\|reads=10\|t=([\d.]+)$',part,re.M)
            require(match and float(match[1])-float(change[int(kind=='low')][3])>=2.6,'level hold')
        m=re.search(r'^private_mce=(\d+)\|private_dsme=(\d+)\|mapped=2\|scope=read-only-thermal$',part,re.M)
        require(m and m[1]!=m[2],'private processes')
        exact(part,f"final_pid={m[1]}|thermal_pid={m[2]}|memory=('normal',)")
        refs=[(int(a),int(b),float(t)) for a,b,t in re.findall('^real='+kind+r'\|peak_mC=(\d+)\|battery_dC=(\d+)\|t=([\d.]+)$',part,re.M)]
        data=[(w,int(b),int(c),int(sf)) for w,b,c,sf in re.findall('^thermal='+kind+r'\|when=(\w+)\|battery=\((-?\d+),\)\|core=\((-?\d+),\)\|surface=\((-?\d+),\)$',part,re.M)]
        require(len(refs)==(4 if kind=='low' else 1),kind+' reference values')
        require([w for w,*_ in data]=={'low':['first','discovered'],'pressure':['first','duplicate'],'mixed':['first']}[kind],kind)
        if kind=='low':
            require(data[0][1:]==(-9999,)*3,'missing late sensors')
            start=re.search(r'^real_sensors_revealed=2\|t=([\d.]+)$',part,re.M)
            require(start and refs[0][2]<float(start[1])<=refs[1][2] and refs[-1][2]>float(start[1])+1,'late discovery')
            refs=refs[1:]
        for when,bat,cpu,surface in data:
            require(surface==-9999,'invented surface')
            if kind=='low' and when=='first':continue
            require(min(r[1] for r in refs)/10-1<=bat<=max(r[1] for r in refs)/10+1,'battery')
            if kind=='pressure':require(cpu==-9999,'accepted duplicate zone')
            else:require(min(r[0] for r in refs)/1000-2<=cpu<=max(r[0] for r in refs)/1000+2,'CPU temperature')
        results[kind]=dict(levels=observed,thermal=data,reference_samples=len(refs))
    return results

def verify(d):
    archive,program=build(d)
    names=set();runs=[]
    for i,name in enumerate(('mon-probe1-20261219-060450.log','mon-probe2-20261219-060532.log'),1):
        require(archive==(d/f'probe{i}.tar').read_bytes() and program==(d/f'probe{i}.sh').read_text(),'probe identity')
        s=(d/name).read_text()
        names.add(re.search(r'^run=(marble-stage-mon[.]\w+)$',s,re.M)[1])
        runs.append(analyze(s))
    require(len(names)==2,'temporary identifiers')
    edits=['psi=fixture','thermal=real-readonly','real_sensors_revealed=2','reads=10','mapped=2',
           'signal=member=sig_memory_level_ind|value="unknown"','level=low|value=critical',
           'level=pressure|value=normal','level=mixed|value=critical','mce=335','cleanup=0','phone_probe_exit=0',
           'core=(-9999,)','surface=(-9999,)','cpu_zones=13','private=3','available=bad']
    for item in edits:
        require(item in s,'test data')
        try:analyze(s.replace(item,'broken',1))
        except ValueError:continue
        raise ValueError(item)
    post=(d/'mon-final-20261219-061538.log').read_text()
    exact(post,'boot_end='+boot,'end='+boot,'test_payload=absent|boot='+boot,
          'application_abi=7.2.8','get_display_status=s "off"','failed=0','tmp_roots=0','monitor_dirs=0',
          'db=795','baseline_pid=994','system_process=mce|pid=335','system_process=dsme-server|pid=328',
          'system_process=sensorfwd|pid=7872','audio11=preserved|top_legacy=Y|tdm_endpoint=2|pulse=14539|lipstick=14607')
    require(post.count('.ko: OK')==6,'candidate 11')
    return dict(boot=boot,real_device=True,production_activated=False,live_memory='unknown',live_temperature=-9999,
        induced_real_pressure=False,pressure_input='fixture',sensor_input='real/read-only',distinct_runs=len(names),
        private_process_pairs=6,observed_signals=sum(len(p['levels']) for r in runs for p in r.values()),
        trials=runs,negative_cases=len(edits),hadk39=False,hadk48=False)
if __name__=='__main__':print(json.dumps(verify(Path(sys.argv[1]).resolve()),sort_keys=True,indent=2))

