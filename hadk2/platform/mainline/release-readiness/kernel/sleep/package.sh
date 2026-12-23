#!/bin/bash
export COPYFILE_DISABLE=1
# Build the optional activated-in-lab DSME profile only for the matching ABI.
set -euo pipefail
export SOURCE_DATE_EPOCH=1797552000 LC_ALL=C TZ=UTC
[[ "$PWD" = /var/tmp/marble-kabi.*/sleep-virt && "$(uname -m)" = aarch64 ]]
ref=../power-abi/board-display
name=adaptation-marble-dsme-temperature
[[ "$1" =~ ^[a-z0-9-]+$ ]]
case "${2:-guard}" in
 guard) so=protected.so; hash=1bf05419696b66316aceee85a2e087b0a1d8e50f7ad09e78d05397b0ac793237; rev=3;;
 timing) so=earlier.so; hash=711aacbd9468efd8664e4cee4932afc2883661b430139ffba82bba50ed126b7f; rev=4;;
 *) exit 3;;
esac
mkdir "$1"
out=$(realpath "$1")
(cd "$ref";sha256sum --strict -c - <<'HASH'
53c5eac1002b7eb78b4ef72072c7b1eb8c9ea8a5f895ded6a65a0731435c8225  staged/usr/lib64/dsme/marble-thermal.so
18002f90f859cc7c63cab9779fd519bb033dd03329aa0c7fb755443a89a63691  staged/etc/dsme/modules.conf
bfa4e9c81cdbc0e7f75490fab9755553491535af72768817ee61ce55b7f14607  final1/specs/adaptation-marble-dsme-temperature.spec
697abc43888bc0f4a28ee8e8ba288ede6fec96b4585d16b0b4aed758895f2fcb  final1/board/adaptation-marble-dsme-temperature-0.1-1.hadk2.2.aarch64.rpm
HASH
)
echo "$hash  $so"|sha256sum -c -
cp "$ref"/final1/board/"$name"-*.rpm "$out/previous.rpm"
mkdir -p "$out/payload/etc/dsme" "$out/payload/usr/lib64/dsme"
install -m755 "$so" "$out/payload/usr/lib64/dsme/marble-iphb.so"
install -m755 "$ref/staged/usr/lib64/dsme/marble-thermal.so" "$out/payload/usr/lib64/dsme/"
sed 's/^iphb\.so$/marble-iphb.so/' "$ref/staged/etc/dsme/modules.conf" > "$out/payload/etc/dsme/modules.conf"
grep -Fxq marble-iphb.so "$out/payload/etc/dsme/modules.conf"
python3 - "$ref/final1/specs/$name.spec" "$out/$name.spec" <<'PY'
from pathlib import Path
import sys
s=Path(sys.argv[1]).read_text().replace('Release: 1.hadk2.2','Release: 1.hadk2.3').replace('AutoReqProv: no','AutoProv: no')
s=''.join(line for line in s.splitlines(True) if not line.startswith(('Requires: ld-linux-aarch64','Requires: libc.so.6')))
s=s.replace('Summary: Marble engineering rebuild of adaptation-marble-dsme-temperature','Summary: Marble temperature observer and wake-event delivery')
s=s.replace('if [ -e /etc/dsme/modules.conf ]',"""echo 'e45874106dfdadc84285e39eaa3b7b695e44c18941f8f89cbffa73bed1554748  /usr/lib64/dsme/iphb.so'|sha256sum -c -
if [ -e /etc/dsme/modules.conf ]""")
s=s.replace(' [ "$1" -gt 1 ]',''' [ ! -L /etc/dsme/modules.conf ] || exit 1
 echo "18002f90f859cc7c63cab9779fd519bb033dd03329aa0c7fb755443a89a63691  /etc/dsme/modules.conf"|sha256sum -c -
 [ "$1" -gt 1 ]''')
s+='%attr(0755,root,root) /usr/lib64/dsme/marble-iphb.so\n'
Path(sys.argv[2]).write_text(s)
PY
if [ "$rev" = 4 ];then
 sed -i 's/^Release: 1.hadk2.3$/Release: 1.hadk2.4/' "$out/$name.spec"
fi
cd "$out"
find payload -exec touch -d "@$SOURCE_DATE_EPOCH" {} +
rpmbuild -bb --define "_topdir $out/rpm" --define "_sourcedir $out" --define '_buildhost marble-hadk' --define '_binary_payload w6.zstdio' --define 'clamp_mtime_to_source_date_epoch 1' --define 'use_source_date_epoch_as_buildtime 1' "$name.spec"
cp rpm/RPMS/aarch64/*.rpm updated.rpm
rpm -K --nosignature updated.rpm previous.rpm
rpm -qpl updated.rpm > files
rpm -qp --requires updated.rpm > requires
rpm -qp --scripts updated.rpm > scripts
[ "$(wc -l < files)" -eq 3 ]
grep -Fxq 'kernel-uname-r(7.2.8-marble-hadk2)' requires
grep -Fq 'libglib-2.0.so.0' requires
! grep -E 'systemctl|reboot|start-stop-daemon|modprobe' scripts
sha256sum updated.rpm previous.rpm payload/etc/dsme/modules.conf > hashes
cat hashes
