#!/bin/bash
# Revision 3 merges the tested DSME and USB candidates without touching r2.
set -euo pipefail
umask 077
export LC_ALL=C
base=$(pwd -P)
[[ "$base" =~ ^/var/tmp/marble-kabi[.][A-Za-z0-9]+$ && "$(id -u)" != 0 ]]
ref=$base/integration/revision2
[[ -d "$ref" && ! -L "$ref" ]]
r=$base/integration/revision3
[ ! -e "$r" ]
sha256sum -c - <<'HASH'
b9981e4c9dbb290ed4ca84b2401a934a8187db4f662c4fc2e23f6cd0f21a298d  sleep-virt/rpm-clock-1/updated.rpm
a066b04efc3f77818d49fa13e9aa26aa1b228b419e16594ae4ef0603a17521ca  usb-release/build-2/rpm-final/adaptation-marble-usb-modes-0.86.0+mer71-1.aarch64.rpm
74edc2796256839a84a7d304de32c0057fbf94b8d6a1c6e49336efd4f148f2ec  integration/revision2/guest.sh
a34ee7f7578b006746697c2595705d9ea00d4f297cdb0bcff9ffbe1974dd63d9  integration/revision2/run-guest.sh
160f46fda57bb3b2731d9590311bde44a93aa8fc2d6650f397a7e74681c961eb  integration/revision2/manifest.py
10192e1947b7aa5646d52ada78a73ca1c22ba5bd8b7981e94361ba12e453dd7b  integration/revision2/reconcile.py
e852389eda11f14e35e5bf3a9e28abf6763db90da8ef98c4dec6a92c4160e3f6  integration/revision2/final.sha256
7377fba3a14dd814fdf86bed6121d5fef0db997d8ce990704ece34e21f680847  integration/revision2/display-posttrans.sh
450f2982195c7c6b0cfd379cf536d1c68f9c977985a4938e0c3bae400a16b46f  integration/revision2/radio.sh
HASH
(cd "$ref"/final1; sha256sum -c --quiet ../final.sha256)
mkdir "$r"
cd "$r"
cp -a --reflink=auto "$ref"/{display-posttrans.sh,radio.sh,extra,extra.sha256,final1,installed.tsv,known.tsv,legacy,packaging,pkg01,private,runtime.sha256,stock} .
sudo -n cp -a --reflink=auto "$ref/seed" seed
mkdir reports
mv final1/board/adaptation-marble-dsme-temperature-0.1-1.hadk2.2.aarch64.rpm previous-dsme.rpm
cp "$base"/usb-release/build-2/rpm-final/*.rpm final1/board/
cp "$base/sleep-virt/rpm-clock-1/updated.rpm" final1/board/adaptation-marble-dsme-temperature-0.1-1.hadk2.4.aarch64.rpm
(cd final1;sha256sum base/*.rpm board/*.rpm)>final.sha256
[ "$(wc -l < final.sha256)" -eq 42 ]
for f in run-guest.sh manifest.py reconcile.py;do
  sed 's/revision2/revision3/g' "$ref/$f" > "$f"
done
python3 - "$ref" <<'PY'
from pathlib import Path
import sys
s=(Path(sys.argv[1])/'guest.sh').read_text()
for before,after,count in [('-eq 47 ]','-eq 48 ]',1),('upgrade=47|','upgrade=48|',1),('-eq 795 ]','-eq 796 ]',2)]:
    assert s.count(before)==count
    s=s.replace(before,after)
s=s.replace('  manifest installed',"""  sha256sum -c - <<'LIVE'
711aacbd9468efd8664e4cee4932afc2883661b430139ffba82bba50ed126b7f  /usr/lib64/dsme/marble-iphb.so
e45874106dfdadc84285e39eaa3b7b695e44c18941f8f89cbffa73bed1554748  /usr/lib64/dsme/iphb.so
53c5eac1002b7eb78b4ef72072c7b1eb8c9ea8a5f895ded6a65a0731435c8225  /usr/lib64/dsme/marble-thermal.so
ef8336dc3d0bffe5d5bfbd775ae61f2a4ad3c480493380da7d80c28158faa9ac  /etc/dsme/modules.conf
d8ea19c0b3d5c53592ccd1b16b1f8c8a6436700bbf614461428eb2c4e2cf5d1b  /usr/libexec/marble-usb/usb_moded
43eb863f10a2b09431bfe4095326d9c0176d296b2dcf2fea82598d8f1d75380c  /usr/sbin/usb_moded
LIVE
  manifest installed""")
s=s.replace('  rpm -U --oldpackage --test legacy/old/*.rpm stock/*.rpm','''  rpm -e --test adaptation-marble-usb-modes
  rpm -e adaptation-marble-usb-modes
  rpm -U --oldpackage --test legacy/old/*.rpm stock/*.rpm''')
Path('guest.sh').write_text(s)
PY
bash -n run-guest.sh
sh -n guest.sh
for step in prepare install undo legacy upgrade downgrade;do
 echo "start=lab9/$step"
 bash run-guest.sh lab9 "$step" > "lab9-$step.log" 2>&1 || { tail -16 "lab9-$step.log";exit 2; }
 tail -1 "lab9-$step.log"
done
for step in prepare install;do
 echo "start=lab10/$step"
 bash run-guest.sh lab10 "$step" > "lab10-$step.log" 2>&1 || { tail -16 "lab10-$step.log";exit 3; }
 tail -1 "lab10-$step.log"
done
for op in lab9-install lab10-install;do
 cmp "reports/$op/installed.tsv" reports/lab9-upgrade/installed.tsv
 cmp "reports/$op/defaults" reports/lab9-upgrade/defaults
done
cmp reports/lab9-upgrade/defaults ../revision2/reports/lab8-install/defaults
cmp reports/lab9-prepare/prepared.tsv reports/lab9-undo/returned.tsv
cmp reports/lab9-legacy/legacy.tsv reports/lab9-downgrade/returned.tsv
echo "revision3=pass|kernel=1|adaptation=41|graphics=6|total=48|installed=796|overlay=1|physical=0"
