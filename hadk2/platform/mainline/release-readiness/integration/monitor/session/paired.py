#!/usr/bin/env python3
"""Exercise the exact two DSME modules from the hadk2 RPM without installing it."""
from sustain import change
from trial import verified
from pathlib import Path
here=Path(__file__).resolve().parent
CURRENT_RPM='43afeca223c34816a0058a23a36fe7062fb55a710a79aeb6a0631dd3d0819e6c'
NEXT_RPM='69b4c727833e94dcbb48960983f6b3c6226eac0d4a03999e3d079fba76c2fcb3'
def use_payload(d,out,parts,enter,q):
    package=d/'pack2/hadk2.rpm'
    verified(package,NEXT_RPM)
    parts['staged.rpm']=package
    enter=change(enter,"'^(heartbeat|iphb|","'^(heartbeat|marble-iphb|")
    enter=change(enter,' /etc/dsme/modules.conf >',' "$PWD/package/etc/dsme/modules.conf" >')
    a=enter.index('if [ -e observer.so ];then')
    b=enter.index('cp query drop',a)
    enter=enter[:a]+'''[ "$1" = repair ] ||exit 46
mount -t overlay -o "ro,nosuid,nodev,lowerdir=$PWD/package/usr/lib64/dsme:/usr/lib64/dsme" overlay "$r/usr/lib64/dsme"
cmp "$PWD/package/usr/lib64/dsme/marble-thermal.so" "$r/usr/lib64/dsme/marble-thermal.so"
cmp "$PWD/package/usr/lib64/dsme/marble-iphb.so" "$r/usr/lib64/dsme/marble-iphb.so"
'''+enter[b:]
    q=change(q,"grep -Fq '/iphb.so' /proc/\"$dsme\"/maps",'''grep -Fq '/marble-iphb.so' /proc/"$dsme"/maps
if grep -Fq '/iphb.so' /proc/"$dsme"/maps;then exit 48;fi
echo "iphb_mapped=$(sha256sum /usr/lib64/dsme/marble-iphb.so|cut -d' ' -f1)"''')
    return enter,q
