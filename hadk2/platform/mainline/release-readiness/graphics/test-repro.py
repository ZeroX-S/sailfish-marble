#!/usr/bin/env python3
"""Compare original builder outputs, corrected Mesa compilation and phone trials."""
from pathlib import Path
import hashlib,json,re,sys,tarfile,subprocess
from verify import valid,grouped,sha,present,require,device
here=Path(__file__).resolve().parent
def read(p):return json.loads(p.read_text())
def verify(d):
    rollback=(d/'cow.log').read_text()
    present(rollback,'kernel-adaptation-halium-marble-hadk2-7.2.8-1.aarch64',
            'libhybris-0.0.5.58-1.14.1.bso.marble1.aarch64','offline_rpm_pair=pass|headers=795|upgrade=1|downgrade=1|removed=1')
    require(re.findall(r'^overlay_verify=(\d+)[|]graphics_owners=unchanged$',rollback,re.M)==['1','2','1'],'offline transaction incomplete')
    broken=read(d/'ordering.json')
    fixed=read(d/'stable.json')
    require(broken['inputs']==fixed['inputs'] and fixed['groups']['.o']==1116,'compilation size changed')
    require(len(broken['changed'])==5 and len(broken['headers'])==3 and
            broken['differing_libraries']==['libvulkan_freedreno.so'],'ordering control')
    require(all(a!=b for a,b in broken['headers'].values()),'header control')
    require(sorted(fixed['headers'])==sorted(broken['headers']),'missing generator checks')
    require(not fixed['changed'] and not fixed['differing_libraries'] and
            all(a==b for a,b in fixed['headers'].values()),'generation unstable')
    pins=read(here/'release2.json')
    name='adaptation-marble-private-turnip-26.1.0-2.aarch64.rpm'
    for d1 in (d/'rpm4',d/'rpm5'):
        require(sha(d1/name)==pins['rpm'] and (d1/'SHA256SUMS').read_text().split()==[pins['rpm'],name],'RPM not pinned')
        require(pins['icd']+'  lib/libvulkan_freedreno.so' in (d1/'files.sha256').read_text().splitlines(),'ICD mismatch')
        require((d1/'paths').read_text()==(d/'rpm1/paths').read_text(),'file inventory changed')
        require(len((d1/'provides').read_text().splitlines())==2 and all(x.startswith('adaptation-marble-private-turnip') for x in (d1/'provides').read_text().splitlines()),'global provider')
    require(sha(d/'runtime2.tar')==pins['archive'],'trial input')
    with tarfile.open(d/'runtime2.tar') as tar:
        files=tar.getmembers();require(len(files)==8 and all(f.isfile() for f in files),'archive layout')
        for line in tar.extractfile('SHA256SUMS').read().decode().splitlines():
            h,n=line.split()
            require(sha(d/'rpm4'/n if n==name else d/n)==hashlib.sha256(tar.extractfile(n).read()).hexdigest()==h,n)
    expected=subprocess.check_output([sys.executable,'-B',str(here/'generate-runtime.py'),'--alpha'])
    runs=[]
    for tag in ('release2-a','release2-b'):
        root=d/tag
        require((root/'suite.sh').read_bytes()==expected,tag+' script')
        s=(root/'suite.log').read_text()
        report=valid(s,alpha=True)
        require(report==read(root/'result.json') and report['boot']==device,'incomplete trial')
        present((root/'post.log').read_text(),'candidate_install=0|temporary_roots=0|traces=0','compositor=stock-adreno|private_paths_loaded=0',
           'gpu=suspended','failed=0','display=4','08af9a87c6b459d57308d40cf68dfdcf13f8435c2bf0ad6e5fcd399a5b2d5f59  -')
        present((root/'audio.log').read_text(),'boot='+device,'audio11=preserved|top_legacy=Y|tdm_endpoint=2|pulse=14539|lipstick=14607')
        require(report['rendered_pixels']==54610176 and report['alpha_pixels']==20736000,'pixel count')
        require(grouped(report)['pkg']['ahb']==0 and report['phases']['pkg-alpha']['submitted']>0,'untested alpha pipeline')
        runs.append(report)
    require(runs[0]['run']!=runs[1]['run'],'duplicate run ID')
    mutations=[('private_alpha=pass','private_alpha=bad'),('qt_alpha_sequence=pass','qt_alpha_sequence=bad'),
               ('test=pkg-alpha|rc=0','test=pkg-alpha|rc=2')]
    for a,b in mutations:
        require(s.count(a)==1,a)
        try:valid(s.replace(a,b),alpha=True)
        except ValueError:continue
        raise ValueError('accepted invalid alpha trial')
    return dict(boot=device,private=True,production_changes=False,rpm=pins['rpm'],clean_builds=2,
                checked_build_outputs=fixed['inputs'],repeated_trials=runs,
                submissions=sum(grouped(r)['pkg']['submitted'] for r in runs),frames=48,
                pixels=sum(r['rendered_pixels'] for r in runs),
                alpha_pixels=sum(r['alpha_pixels'] for r in runs),ahb_errors=0,release_accepted=False)
if __name__=='__main__':print(json.dumps(verify(Path(sys.argv[1])),sort_keys=True,indent=2))
