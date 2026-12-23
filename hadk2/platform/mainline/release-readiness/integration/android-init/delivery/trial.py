#!/usr/bin/env python3
"""Validate actual package material in RAM, outside all production namespaces."""
from recipe import *
import io, tarfile
RELEASE='96b157f72d6ff4935ac51241f36ed7be8a82280ceb91ea7396d68c7cde63696b'
HEADER='1831dc48ca31ec7659437da035d83155692494d1'
STD='board/adaptation-marble-halium-official-std-0.1-19.hadk2.2.aarch64.rpm'
READINESS='board/adaptation-marble-startup-readiness-0.1-2.hadk2.2.aarch64.rpm'
def board_data(d):
    ld=d.parent/'sensor-events-20261219'
    table=checked(ld/'policy-joint/mobile.sha256','fdcd789dd2c03403950edb94f70860324e8c4d57573f7cbaef46d48455ebb41f')
    hashes={row[66:]:row[:64] for row in table.decode().splitlines()}
    with tarfile.open(ld/'integration/mobile.tar','r:') as t:
        for pkg in (STD,READINESS):
            content=t.extractfile(pkg).read()
            need(sha(content)==hashes[pkg],pkg)
            for path,h in PIN.items():
                if path in ('usr/share/marble-halium/android.conf','run/marble-halium-sensors/sscrpcd.rc',BIN+'busybox'):continue
                if ('marble-startup/' in path or 'zz-marble' in path)!=(pkg==READINESS):continue
                res=subprocess.run(['bsdtar','-xOf','-','./'+path],input=content,capture_output=True,timeout=6,check=True)
                need(sha(res.stdout)==h,path)
                yield 'parts/'+path,res.stdout
def body(d,parts,raw,exercise):
    entries=dict(parts)
    entries.update({'policy.rpm':raw,'exercise.sh':exercise})
    need(len(entries)==7,'component count')
    entries['SHA256SUMS']=digests(entries)
    buf=io.BytesIO()
    with tarfile.open(fileobj=buf,mode='w',format=tarfile.USTAR_FORMAT) as t:
        for k,v in sorted(entries.items()):
            info=tarfile.TarInfo(k);info.size=len(v);info.mode=0o600;t.addfile(info,io.BytesIO(v))
    return buf.getvalue()
def trial(d,pkg,exercise):
    packet=body(d,board_data(d),pkg,exercise)
    need(len(packet)<100000,'delivery size')
    wrapper=(HERE/'standalone.sh').read_text().replace('ARCHIVE_SHA',sha(packet))
    for s in [wrapper.encode(),exercise]:subprocess.run(['sh','-n'],input=s,check=True,timeout=3)
    return packet,wrapper
if __name__=='__main__':
    os.umask(0o077)
    d=Path(sys.argv[1]).resolve()
    need(d.name=='init-delivery-20261219' and len(sys.argv)==3 and re.fullmatch('case[0-9]+',sys.argv[2]),'DIR caseN')
    folder=d/sys.argv[2];folder.mkdir()
    pkg=checked(d/'build1/policy.rpm',RELEASE)
    script=(HERE/'exercise.sh').read_bytes()
    packet,wrapper=trial(d,pkg,script)
    (folder/'trial.tar').write_bytes(packet)
    (folder/'trial.sh').write_text(wrapper)
    (folder/'exercise.sh').write_bytes(script)
    print('trial',len(packet),sha(packet),sha(wrapper.encode()))
