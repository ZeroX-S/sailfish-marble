#!/usr/bin/env python3
"""Verify both the negative control and the live, installed file. No SSH."""
from pathlib import Path
import sys,json,hashlib,re
if not __debug__:sys.exit('assertions required')
def hashfile(p):
    with p.open('rb') as f:return hashlib.file_digest(f,'sha256').hexdigest()
def prove(root):
    d=root/'monitor'
    boot='717ffe79-92d6-44ea-80ed-e52a7fd3abc7'
    v2='93ff94534aff3796ff49f7e8ae17c6c9836451e40df6bc9cada46880bee3678c'
    v1='e5c830cb65465d66f036c498fde18b09a017507dfde862d752750ac95fea1640'
    assert hashfile(d/'nine.tar')=='9cfba2bc73e3c91c4417defc2eb23b9d40bf16aee28a5db4b248af047032147e'
    assert hashfile(d/'psi-update.tar')=='90b11f2d30c829adef828a56e71c2644731e927b75d95da38493fbf330df990d'
    assert hashfile(d/'v1.so')==v1 and hashfile(d/'v2.so')==v2
    def log(p):
        s=p.read_text()
        assert 'boot='+boot in s and 'cleanup=0' in s and 'phone_probe_exit=0' in s and 'sailfish_test=ready' in s,p
        return s
    for name in ('update01','update02'):
        s=log(d/(name+'.log'))
        assert len(re.findall(r'^test_root=.*[|]verify=pass$',s,re.M))==2
        assert 'production_simulation=pass' in s
        if name=='update02':
            assert 'only_package_changed=1|reverse_simulation=pass|service_activation=pending' in s
    observations=[]
    for check in ('eight','nine'):
        s=log(d/(check+'.log'))
        assert 'production_pids=unchanged' in s and 'memory_unit_cases=42' in s
        assert re.findall(r'^psi_fds=([0-9]+)$',s,re.M)==['0','2','2','2','0']
        assert s.count('CapEff:\t0000000000000002')==s.count('CapBnd:\t0000000000000002')==5
        assert s.count('NoNewPrivs:\t1')==s.count('cpu_zones=13|sysfs=read-only')==5
        assert s.count('nul=0|write=-1|errno=22')==s.count('nul=1|write=20|errno=0')==10
        assert s.count("memory=('normal',)")==5
        assert [a.split('|')[1] for a in s.splitlines() if a.startswith('provider=')]==[v1,v2,v2,v2,v1]
        views=re.findall(r'^dsme=([^|]+)\|pre_dC=(\d+)\|battery=\((\d+),\)\|post_dC=(\d+)\|pre_cpu_mC=(\d+)\|core=\((-?\d+),\)\|post_cpu_mC=(\d+)\|surface=\(-9999,\)$',s,re.M)
        refs=re.findall(r'reference_min_mC=(\d+)\|reference_max_mC=(\d+)\|samples=14',s)
        assert len(views)==len(refs)==5
        for i,(row,ref) in enumerate(zip(views,refs)):
            mode,before,bat,after,_,cpu,_=row
            assert mode==(['old','live','missing','live','old'] if check=='nine' else
                          ['old','fixed','fixed-missing','fixed','old'])[i]
            a,b=map(int,ref)
            assert min(int(before),int(after))-5<=int(bat)*10<=max(int(before),int(after))+5
            if i==2:assert cpu=='-9999'
            else:assert a-1500<=int(cpu)*1000<=b+1500
            if check=='nine':observations.append(dict(mode=mode,core=int(cpu),battery=int(bat)))
    assert hashfile(root/'current.tsv')=='08af9a87c6b459d57308d40cf68dfdcf13f8435c2bf0ad6e5fcd399a5b2d5f59'
    old=set((root/'installed.tsv').read_text().splitlines());new=set((root/'current.tsv').read_text().splitlines())
    assert len(old)==len(new)==795 and len(new^old)==2
    assert all(s.startswith('adaptation-marble-mce-memory\t') for s in (new^old))
    assert next(iter(new-old)).endswith('75bd3d61fc71463f2265d230941daa219ff7fa98')
    post=(root/'post-next-start.log').read_text()
    assert 'psi_monitors=0|state=pending' in post and 'memory=s "unknown"' in post and 'activation_probe=complete|unmet=6' in post
    assert 'audio11=preserved|top_legacy=Y|tdm_endpoint=2|pulse=14539|lipstick=14607' in (root/'post-probe-preserved-audio11.log').read_text()
    return dict(live_rpm='adaptation-marble-mce-memory-0.1-2.aarch64',active=False,
                masked_sensor_negative=True,unprivileged_control_errno=22,psi_descriptors=[0,2,2,2,0],
                isolated_dbus_readings=observations,production_temperature_missing=True,surface_estimate_missing=True)
if __name__=='__main__':print(json.dumps(prove(Path(sys.argv[1])),indent=2,sort_keys=True))
