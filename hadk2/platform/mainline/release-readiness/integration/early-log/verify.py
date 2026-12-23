#!/usr/bin/env python3
"""Recompute early-log facts. No compiler, SSH, boot, device operations or full disk reads."""
import sys,re,json,hashlib
from pathlib import Path
from build import need,sha,checked,setup,here
from coverage import evaluate,assess,parse,FIELDS,PHASES,ERRORS,APP,UNIT
from lab import script
from stage import BB,FDT,KERNEL
from unpack import PAIR,IMAGE
BOOT='717ffe79-92d6-44ea-80ed-e52a7fd3abc7'
LOGS={
 'current':('early-inventory-20261219-101854.log','cbdbf5ae7b3acbe1bc1e34468dd46d60615021cd147ef650eaae1567318b8b0c'),
 'storage':('journal-storage-20261219-101944.log','04f8dc619bd3c237723865faebae0854c4e4d2c873aec2dfcb681d44138b9313'),
 'segments':('journal-segments-20261219-102015.log','2c6066cada11796f50674ecd712d85514d856df44c0e4058f8c57db162d86833'),
 'live':('window-physical1-20261219-102633.log','29e950af416f156dfe169e955203881103802bb0c9781d64413a9fb39ecfa41c'),
 'absent':('early-missing-20261219-103227.log','6ca5061ab5d81d64557325d3d20b88be40d7a30315f92ebad85417d3762806b7'),
 'end':('early-end-20261219-103251.log','62fdfed7cc563e605bfa691943acb179388612a3712975ea32cdf382a0e05d50')}
VIEWS=['b3d1f25ef3739b24737ef36759bc72ff855613a0c5f54c43e47ca2c220e3af91',
       '6e7e8552619bdd91a4ca64f678e06aaabd1a99d9e98527a0e211e460a5ae615e']
def exact(s,*lines):
    for line in lines:need(s.splitlines().count(line)==1,line)
def one(s,p):
    a=re.findall(p,s,re.M);need(len(a)==1,p);return a[0]
def processes(s):return re.findall(r'^process=[a-z_-]+\|pid=\d+\|start=\d+$',s,re.M)
def before(logs):
    inv,store,segments,end=[logs[k] for k in ['current','storage','segments','end']]
    for s in [inv,store,segments,end]:exact(s,'end='+BOOT)
    exact(inv,'boot='+BOOT+'|kernel=7.2.8|arch=aarch64|os=5.3.0.26','Device model: Redmi Note 12 Turbo (marble / 23049RAD8C)',
          'installed=systemd-238+git27-1.17.1.jolla.aarch64|6bce3013b6e0e16a91ad24fd78d9d649711cd39d',
          'installed=adaptation-marble-boot-history-0.1-1.noarch|63b9c3b01febb9e643d4a1fbb926f8551c4fffea',
          'setting=/etc/systemd/journald.conf|SystemMaxUse=50M','setting=/etc/systemd/journald.conf|RuntimeMaxUse=1M',
          'CONFIG_LOG_BUF_SHIFT=17','CONFIG_LOG_CPU_MAX_BUF_SHIFT=12','journal_sequence=5824')
    short=one(inv,r'^stream=short\|records=(\d+)\|first=([\d.]+)\|last=([\d.]+)\|early=0\|reordered=0\|version=0\|model=0\|ahb=(\d+).*')
    source=one(inv,r'^journal_clock=us\|records=(\d+)\|first=(\d+)\|last=\d+\|source_records=(\d+)\|orig=(\d+)\|end=(\d+)\|kernel=(\d+)\|early=0\|reordered=0\|boots=1$')
    need(source[0]==short[0]==source[2]==source[5]=='4869' and
         int(source[3])==round(float(short[1])*1e6)==8350173 and int(source[4])==round(float(short[2])*1e6),'timestamps')
    exact(store,'boot='+BOOT+'|os=5.3.0.26|kernel=7.2.8','ActiveEnterTimestampMonotonic=2897841',
        'ExecMainStartTimestampMonotonic=2829025','Archived and active journals take up 50.0M in the file system.')
    history=re.findall(r'^idx=(-?\d+)\|kernel=(\d+)\|first=(\d+)\|last=\d+\|version=0\|model=0$',store,re.M)
    need([h[0] for h in history]==['0','-1','-2'],'boot indexes')
    times=[int(t) for _,_,t in history]
    need(all(8000000<t<9000000 for t in times),'old retention')
    pieces=re.findall(r'^segment=(\d+)\|n=(\d+).*?\|original=(\d+)\|source=(\d+),(\d+)\|version=0\|model=0\|ahb=(\d+)\|',segments,re.M)
    need(len(pieces)==8 and len(set(row[0] for row in pieces))==8 and all(x[1]==x[2] for x in pieces),'segments')
    need(sum(int(x[1]) for x in pieces)==4880 and sum(int(x[5]) for x in pieces)==int(short[3])==282,'total records')
    need(min(int(x[3]) for x in pieces if int(x[1]))==times[0],'no earlier block')
    need(segments.count('segment=kernel|n=4880|receive=8348191,')==1 and 'segment=init|n=3500|receive=8347547,' in segments,'PID 1 vs kernel')
    refs=processes(inv)
    need(len(set(refs))==len(refs)==6 and sorted(refs)==sorted(processes(end)),'restarts')
    exact(end,'early_boot='+BOOT+'|kernel=7.2.8','clean=1|early_units=0|private_mounts=0',
          'fd_kind=1:b','journald_restarts=0','boot_summary=0:0:600','started_ms=3413','finished_ms=50023',
          'visible_samples=82','lit_samples=82','kgsl_ahb=121',
          'audio11=preserved|top_legacy=Y|tdm_endpoint=2|pulse=14539|lipstick=14607')
    need(len(set(re.findall('^([a-z0-9.-]+[.]ko): OK$',end,re.M)))==6,'audio inputs')
    need(int(one(end,r'^journal_sequence=(\d+)$'))>5824,'cursor')
    exact(logs['absent'],'boot='+BOOT+'|kernel=7.2.8|os=5.3.0.26','early_window=absent')
    return dict(first_kernel_us=times[0],journal_head_us=int(source[1]),recent_boot_heads_us=times,
        journald_started_us=2829025,flush_active_us=2897841,journal_files=len(pieces),matched_records=4880,
        kgsl_ahb=int(short[3]),missing_early_proven=True,root_cause_proven=False)
def build(d):
    m,ext,inner,items=setup(d)
    sub=d/'build1'
    manifest=checked(sub/'inputs.sha256','4ad392cc0d9b3f6d9ef6ec9af3cd18076852102fb88ccd72ecd8b3a691f3841a')
    pins={k:v for k,(_,v) in items.items()}
    pins.update({'compile.sh':sha((here/'compile.sh').read_bytes()),'inside.sh':sha(inner.encode())})
    need(''.join(pin+'  '+k+'\n' for k,pin in sorted(pins.items())).encode()==manifest,'compiler inputs')
    need((sub/'inside.sh').read_text()==inner and (sub/'invoke.sh').read_text()==ext.replace('MANIFEST_PIN',sha(manifest)),'private tool view')
    checked(sub/'compile.sh',pins['compile.sh'])
    t=checked(sub/'build.log','42991e8eeab747984446d9e02480f314c16f90d3932aba5f5fa91e6c42131302').decode()
    exact(t,'boot='+BOOT,'end='+BOOT,'build=single|cpu=0|jobs=1|caps=0|vmem_kib=170000|kmsg=absent',
        'static=1|dependencies=0|fixture_in_payload=0|size=598784','production_pid=7872','final_pid=7872',
        'parser=passed|bad_text=12|embedded_nul=1|valid=12|user_spoof_ignored=2|sensitive_text=0|gap=1|backwards=1',
        'private_build_cleaned=yes|rc=0','exit=0')
    blob=checked(sub/'window',APP)
    need(blob==(d/'staged/reader').read_bytes() and len(blob)==598784 and t.count(APP+'  window')==2,'reader')
    need(blob[:6]==b'\x7fELF\x02\x01' and blob[18:20]==b'\xb7\x00' and b'omit-this-secret' not in blob,'static AArch64')
    exact((sub/'transfer.log').read_text(),'archive_bytes=51804160|seconds=55.44|rate_limit=1048576')
    need('warning:' not in t and 'error:' not in t,'compile')
    return dict(cpu=0,jobs=1,static_bytes=len(blob),sha256=sha(blob),bad_parser_inputs=13)
def late(s):
    rows=re.findall(r'^schema=.+$',s,re.M)
    result=assess(rows,BOOT,3413000,50023000)
    need(not result['complete'] and not result['ready'] and result['missing_checks']==
        ['from_zero','kernel_and_board','precedes_display','through_handoff'],'late read accepted')
    runs=[parse(row,BOOT,phase) for row,phase in zip(rows,PHASES)]
    need(len({(r['first'],r['last'],r['records']) for r in runs})==1,'independent readers')
    need(all(r['missing']==r['overrun']==r['backwards']==0 for r in runs),'unexpected loss in same snapshot')
    return dict(first=runs[0]['first'],last=runs[0]['last'],records=runs[0]['records'],
                elapsed_us=[r['until_us']-r['begin_us'] for r in runs])
def views(d,logs):
    state=processes(logs['end'])
    target=logs['live']
    need(processes(target)==state*2,'direct read')
    exact(target,'sample=complete|activation=0|boot_observed=0')
    runs=[late(target)];names=[]
    bad=checked(d/'view1/run.log','c778bc80619814f9e2d075b8002a8973089ec34db6c9878ade5ec86ce385d3a8').decode()
    exact(bad,'clean=127|service_change=0|device_boot=0','exit=127')
    need("can't execute 'chroot'" in bad and 'handoff=' not in bad,'unavailable lab')
    cmd,items,manifest=script(d)
    need(sha(manifest)=='17bfd4ed255f53ea170eef941deee7004ccd3c75e77f1fd28e0851469c34c5db','lab contents')
    for i,pin in enumerate(VIEWS,2):
        folder=d/f'view{i}'
        text=checked(folder/'run.log',pin).decode()
        need((folder/'invoke.sh').read_text()==cmd and (folder/'SHA256SUMS').read_bytes()==manifest,'lab transfer')
        names.append(one(text,r'^run=(mbl-window\.\w{8})$'))
        need(processes(text)==state*2 and text.splitlines().count('boot='+BOOT)==2,'same boot and services')
        exact(text,'private=cpu0|nice=19|tmpfs_mib=8|net=lo|systemd=absent|root_data=absent','SHA256SUMS: OK',
              'input=kmsg|access=read-only','unmounted=3|live_units=0','clean=0|service_change=0|device_boot=0','exit=0')
        need(re.findall(r'^lab=initrd-tools\|pid1_invoked=0\|mode=(\w+)$',text,re.M)==
            'unavailable user charge conflict link stale archive'.split(),'lab ordering')
        need(re.findall(r'^refuse=(\S+)\|boot_continues=1$',text,re.M)==
            'unavailable conflict link stale archive'.split(),'fallback')
        for tag,n in [('user',0),('charge',5)]:
            block=text.split('mode='+tag+'\n')[1].split('lab=initrd-tools')[0]
            exact(block,'refuse=duplicate-begin','refuse=duplicate-switch',f'handoff={tag}|masks={n}|unit=exact|reader=manual-only|raw_text=0')
            runs.append(late(block))
    need(len(set(names))==2 and runs[0]['first']<runs[1]['first']<runs[3]['first'],'separate reads')
    return dict(read_sets=runs,isolated_runs=names,rejected_per_run=9,device_boot=False,views_cleaned=True)
def controls():
    test='00000000-0000-4000-b000-000000000001'
    rows=['boot='+test+'|kernel=7.2.8-marble-hadk2|os=5.3.0.26',APP+'  /run/marble-early-log/reader',
        UNIT+'  /run/systemd/system/marble-early-log.service','service=successful|start=2900000|stop=95001000']
    for name,begin,until,lo,hi,start,end in [('begin',801000,810000,0,310,0,800100),
          ('switch',2550000,2570000,190,500,700000,2500000),('follow',3000000,95000500,300,1800,800000,94500000)]:
        data=dict.fromkeys(FIELDS,0)
        data.update(schema='marble-kmsg-1',boot=test,phase=name,begin_us=begin,until_us=until,
            first=lo,last=hi,start_us=start,last_us=end,records=hi-lo+1,kernel=hi-lo+1,
            version=int(name=='begin'),board=int(name=='begin'))
        rows.append('|'.join(f'{k}={v}' for k,v in data.items()))
    rows+=['visible_samples=82','lit_samples=82','started_ms=3413','finished_ms=50023','end='+test]
    fixture='\n'.join(rows)+'\n'
    need(evaluate(fixture,BOOT)['ready'],'positive fixture')
    def reject(sample,old=BOOT):
        try:r=evaluate(sample,old)
        except ValueError:return
        need(not r['ready'],'invalid fixture accepted')
    reject(fixture,test)
    bad=[(APP,'0'*64),(UNIT,'0'*64),('boot='+test,'boot='+BOOT),('end='+test,'end='+BOOT),
        ('kernel=7.2.8-marble-hadk2','kernel=7.2.8'),('start=2900000','start=4000000'),('stop=95001000','stop=95000000'),
        ('phase=switch','phase=follow'),('lit_samples=82','lit_samples=0'),('finished_ms=50023','finished_ms=96000'),
        ('start_us=0','start_us=800000'),('version=1','version=0'),('board=1','board=0'),
        ('first=0','first=1'),('records=311','records=310'),('overrun=0','overrun=1'),('missing=0','missing=2'),
        ('backwards=0','backwards=1'),('until_us=95000500','until_us=90000000'),('phase=begin','phase=begin|unknown=2')]
    bad.extend(('|'+key+'=0','|'+key+'=1') for key in ERRORS)
    for word,wrong in bad:
        need(word in fixture,word)
        reject(fixture.replace(word,wrong,1))
    reject(fixture.replace('first=300|last=1800|start_us=800000','first=505|last=2005|start_us=2501000'))
    reject(fixture.replace('first=0|last=310','first=5|last=315'))
    for i in range(len(rows)):reject('\n'.join(rows[:i]+rows[i+1:]))
    return len(bad)+3+len(rows)
def audit(d):
    reports={k:checked(d/name,pin).decode() for k,(name,pin) in LOGS.items()}
    archive=json.loads(checked(d/'archive.json','0e9108f4b61e8ca143f212fd40a435518e1069be5c540b77b8d58ebeabc6ae7e'))
    need(archive['fit']==IMAGE and archive['boot']==PAIR and archive['reader']==APP and not archive['hardware_boot'],'archive')
    for n in (1,2):
        part=d/f'bundle{n}'
        record=json.loads((part/'report.json').read_text())
        for key in ('boot','fit','reader','init','remaining_padding'):need(record[key]==archive[key],key)
        need(record['dt']==FDT and record['kernel_gzip']==KERNEL and not record['flashed'],'parts')
        for ext in ['boot','fit']:need((part/('offline-only.'+ext+'.bin')).stat().st_size==record[ext+'_bytes'],'image size')
    return dict(boot=BOOT,retention=before(reports),build=build(d),trials=views(d,reports),
                early_rejections=controls(),positive_only_fixture=True,boot_pair=archive,real_early_coverage=False,
                hardware_handoff_tested=False,release_accepted=False,audio=11,physical_changes=False)
if __name__=='__main__':print(json.dumps(audit(Path(sys.argv[1]).resolve()),sort_keys=True,indent=2))
