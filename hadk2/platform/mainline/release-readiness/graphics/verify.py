#!/usr/bin/env python3
"""Full on-disk replay for the Marble KGSL diagnosis and private renderer trial."""
import json,sys,tarfile,hashlib,re,subprocess
from pathlib import Path
from measure import summary,metrics,grouped,check_pixels,sha,require
here=Path(__file__).resolve().parent
device='717ffe79-92d6-44ea-80ed-e52a7fd3abc7'
pkg='adaptation-marble-private-turnip-26.1.0-1.aarch64'
def present(text,*markers):
    for key in markers:require(key in text,key)
def valid(text,alpha=False):
    m=metrics(text)
    modes=['empty','warm','cold','finish','egl','qml']
    if alpha:modes.append('alpha')
    require(list(m['phases'])==['pkg-'+k for k in modes],'unexpected workload')
    for key,stats in m['phases'].items():
        require(stats['submitted']>0 and not stats['ahb'] and stats['created']>=1 and stats['powerups']>0,key)
    require(m['phases']['pkg-cold']['powerups']==3,'no slumber cycles')
    present(text,'private_package=verified|nevra='+(pkg.replace('26.1.0-1','26.1.0-2') if alpha else pkg)+'|paths=18|production=test-only',
            'rollback_package=pass|headers=795|production=unchanged',
            'private_wayland=pass','test=pkg-qml|rc=0','test=pkg-egl|rc=0')
    egl,qt=text.split('test=pkg-egl|rc=0')
    require(egl.count('pixel=')==11 and egl.count('case=')==4,'GLES roundtrip count')
    values=re.findall(r'^pixel=(\d+)[|]rgba=(\d+),64,128,255$',egl,re.M)
    require(values==[(str(i),str(255*(i%2))) for n in (4,3,4) for i in range(1,n+1)],'readback mismatch')
    if alpha:
        qt,blend=qt.split('test=pkg-qml|rc=0')
        require(blend.count('format=0|mismatched=0')==8,'expected ARGB8888')
        present(blend,'private_alpha=pass','qt_alpha_sequence=pass|states=8','test=pkg-alpha|rc=0')
        blend=blend.replace('private_alpha=pass','private_wayland=pass').replace('qt_alpha_sequence=pass','qt_sequence=pass')
        m['alpha_pixels']=check_pixels(blend,'qt')
    total=check_pixels(egl,'egl')+check_pixels(qt,'qt')
    require(total==33874176,'Wayland samples')
    m['rendered_pixels']=total+m.get('alpha_pixels',0)
    return m
def main(d):
    data=summary(d)
    require(data==json.loads((d/'measure.json').read_text()),'reference evidence')
    present((d/'device-facts.log').read_text(),device,'gpu_model=Adreno730v3','qcom,chipid=07030002','qcom,adreno-gpu-gen7-4-0')
    present((d/'formats.log').read_text(),'event=kgsl_gen7_irq_status','"AHBERROR"')
    require((d/'rpm1/SHA256SUMS').read_bytes()==(d/'rpm2/SHA256SUMS').read_bytes(),'repeat packaging')
    artifact=d/'rpm1'/(pkg+'.rpm')
    require(sha(artifact)=='0a2e9bdffd86fd28fe5d84920ba86543da904230765d7b483b0632fa3eebb067','wrong RPM')
    require((d/'rpm1/SHA256SUMS').read_text().split()==[sha(artifact),artifact.name],'rpm records')
    paths=(d/'rpm1/paths').read_text().splitlines()
    require(len(set(paths))==18 and all(p=='/usr/libexec/marble-turnip' or p.startswith('/usr/libexec/marble-turnip/') for p in paths),'paths')
    require(len((d/'rpm1/provides').read_text().splitlines())==2 and all(k.startswith('adaptation-marble-private-turnip') for k in (d/'rpm1/provides').read_text().splitlines()),'system graphics conflict')
    require(sha(d/'runtime.tar')=='ee28fefcfa235413b25a4d2fdb1de1db24e48105e2a52da9e3083fd94d36e2b5','input')
    with tarfile.open(d/'runtime.tar','r:') as tar:
        require(len(tar.getmembers())==6 and all(m.isfile() for m in tar),'trial set')
        records=tar.extractfile('SHA256SUMS').read().decode().splitlines()
        for line in records:
            h,name=line.split()
            require(h==hashlib.sha256(tar.extractfile(name).read()).hexdigest() and
                    h==sha(artifact if name==artifact.name else d/name),name)
    for line in (d/'qt-build.log').read_text().splitlines():
        if re.match('^[a-f0-9]{64}  ',line):
            h,n=line.split()
            p=here/n if n.endswith(('.cpp','.c','.inc')) else d/n
            require(sha(p)==h,n)
    for line in (here/'patches.sha256').read_text().splitlines():
        h,n=line.split()
        f=here/n if n.startswith('turnip-') else here.parents[2]/n
        require(sha(f)==h,n)
    present((d/'stack2.log').read_text(),'tu_cmd_buffer.cc: OK','mesa_full=compiled')
    script=subprocess.check_output([sys.executable,'-B',str(here/'generate-runtime.py')])
    runs=[]
    for i in [2,3]:
        name=f'runtime{i}'
        require((d/(name+'.sh')).read_bytes()==script,name+' remote script changed')
        s=(d/(name+'.log')).read_text()
        m=valid(s);runs.append(m)
        require(m['boot']==device,'mixed device')
        require(grouped(m)['pkg']['ahb']==0,'new bus errors')
    require(runs[0]['run']!=runs[1]['run'],'same log')
    totals={k:sum(grouped(m)['pkg'][k] for m in runs) for k in ('submitted','ahb','powerups','ibs','created')}
    totals.update(wayland_pixels=sum(m['rendered_pixels'] for m in runs),wayland_commits=32)
    def logs(name):
        text=(d/name).read_text()
        present(text,'boot='+device,'end='+device)
        return re.findall(r'^\[.+CP: AHB bus error, .+$',text,re.M)
    last=logs('final-gpu-events.log')
    for log in ['raw01-post.log','wayland2-post.log','qml01-post.log','runtime2-post.log','runtime3-post.log']:
        require(last==logs(log),log+' journal mismatch')
    old=logs('baseline.log')
    require(len(old)==178 and last[:len(old)]==old and len(last)==239,'retained records')
    numeric_errors={}
    for l in last[len(old):]:
        code=re.search(r'DETAILS_0:(0x[0-9a-f]+)',l)[1]
        numeric_errors[code]=numeric_errors.get(code,0)+1
    present((d/'final-post.log').read_text(),'boot='+device,'end='+device,'candidate_install=0|temporary_roots=0|traces=0',
            'compositor=stock-adreno|private_paths_loaded=0','gpu=suspended','display=4','failed=0',
            '08af9a87c6b459d57308d40cf68dfdcf13f8435c2bf0ad6e5fcd399a5b2d5f59  -')
    present((d/'final-probe-preserved-audio11.log').read_text(),'audio11=preserved|top_legacy=Y|tdm_endpoint=2|pulse=14539|lipstick=14607')
    present((d/'final-current.log').read_text(),'system_failed=0','primary_crc32=pass|backup_crc32=pass')
    # Negative controls independently reject lost trace events, missing
    # driver work, wrong pixels, driver recovery and unsuccessful rollback.
    bads=[('trace_loss=0','trace_loss=1'),('recovery=none','recovery=reset'),('mismatched=0','mismatched=9'),
          ('status=CACHE_CLEAN_TS','status=AHBERROR'),('kgsl_issueibcmds','ignore_issue'),
          ('adreno_cmdbatch_retired','ignore_retire'),('callbacks=8','callbacks=7'),
          ('headers=795','headers=794'),('test=pkg-cold|rc=0','test=pkg-cold|rc=1'),
          ('instance_present=no','instance_present=yes'),('qt_swapped=5','qt_swapped=3')]
    for tag,altered in bads:
        require(tag in s,tag)
        try:valid(s.replace(tag,altered,1))
        except ValueError:continue
        raise ValueError('negative control accepted '+tag)
    return dict(boot=device,package=pkg,sha256=sha(artifact),repeats=runs,totals=totals,
                negative_controls=len(bads),retained_before=len(old),retained_after=len(last),additional_retained=numeric_errors,
                affected_system_stack='vendor Adreno / libhybris',default_changed=False,production_hwc_accepted=False)
if __name__=='__main__':print(json.dumps(main(Path(sys.argv[1])),sort_keys=True,indent=2))
