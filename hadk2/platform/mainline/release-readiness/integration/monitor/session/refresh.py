#!/usr/bin/env python3
"""Rebase the rollback inputs on the measured current2 root. Preserve original archives."""
from pathlib import Path
import tarfile,subprocess
from sustain import change

def live_source(d):
    from release import supply,need,sha,manifest,verified
    from paired import CURRENT_RPM
    old='old/adaptation-marble-dsme-temperature-0.1-1.aarch64.rpm'
    new=old.replace('0.1-1.','0.1-1.current2.')
    rows,parts=supply(d)
    with tarfile.open(d.parent/'sensor-events-20261219/integration/mobile.tar','r:') as arc:
        prev=arc.extractfile('old-headers').read()
    need(sha(prev)==rows['old-headers']=='f7f151ad3efc82830704c6f46fe7abad85a20cc660edf7626ffd20a0e0bb3d7b','previous headers')
    now=change(prev,b'10e017bcaa57913de104a7eafcd8c84771331eb8',b'69853de64eb4718c820424c11c37cc44e3dbd58d')
    need(sha(now)=='e889132cde1e810afb9bdfcd3c0d60a7c50f6c13861fe2f5a236735775974f12','measured header set')
    need(rows.pop(old)=='a747e1847e1dd53927449e1da77b23319507a80ea411ea26202454419a46b0a4','rollback source')
    rows[new]=CURRENT_RPM
    parts[new]=verified(d/'pack1/phone.rpm',CURRENT_RPM)
    rows['old-headers']=sha(now)
    parts['old-headers']=now
    parts['SHA256SUMS']=manifest(rows)
    return rows,parts
def refreshed(d):
    from release import recipe,sha,need,REVISED,NEXT_RPM
    rows,parts=live_source(d)
    base=recipe(d)
    new=change(base['run.sh'],sha(base['mobile.sha256']).encode(),sha(parts['SHA256SUMS']).encode())
    new=change(new,b'snapshot initial',b'''[ "$(db -q --qf '%{SHA1HEADER}' adaptation-marble-dsme-temperature)" = 69853de64eb4718c820424c11c37cc44e3dbd58d ]
echo "7c383b5c841016c065de7a3e45784153f68f7905ebd15e4ef277e74a39049919  $root/usr/lib64/dsme/marble-thermal.so" | "$bb" sha256sum -s -c -
echo "observer_base=current2|real_header=matched"
snapshot initial''')
    new=change(new,b'snapshot restored',b'''[ "$(db -q --qf '%{SHA1HEADER}' adaptation-marble-dsme-temperature)" = 69853de64eb4718c820424c11c37cc44e3dbd58d ]
echo "18002f90f859cc7c63cab9779fd519bb033dd03329aa0c7fb755443a89a63691  $root/etc/dsme/modules.conf" | "$bb" sha256sum -s -c -
[ ! -e "$root/usr/lib64/dsme/marble-iphb.so" ]
echo "observer_restored=current2|original_iphb=1"
snapshot restored''')
    for s in (new,new.split(b"<<'BODY'\n")[1].split(b'\nBODY\n')[0]):subprocess.run(['sh','-n'],input=s,check=True)
    base['run.sh']=new
    base['mobile.sha256']=parts['SHA256SUMS']
    need(len(rows)==114 and rows[REVISED]==NEXT_RPM,'new pair')
    return base
