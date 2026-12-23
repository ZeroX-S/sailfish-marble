#!/bin/bash
# Work only on the project-local, original vendor EROFS. This firmware
# remains a private prerequisite. Do not add it to the adaptation archives.
set -euo pipefail
umask 077
[[ "$PWD" = /var/tmp/marble-kabi.*/integration ]]
d=$(mktemp -d "$PWD/vendor.XXXXXXXX")
trap 'rm -rf -- "$d"' EXIT
cat > "$d/vendor.img"
echo "93bc32789172e75f050396db526c06ca9527b5b64ba1d2d44e39db75e93a3d59  $d/vendor.img"|sha256sum -c -
dump.erofs --path=/firmware/vpu20_4v.mbn "$d/vendor.img"
fsck.erofs --extract="$d/tree" "$d/vendor.img" >erofs.log 2>&1
f=$d/tree/firmware/vpu20_4v.mbn
[ -f "$f" ] && [ ! -L "$f" ]
echo "62660bdf0112255b9f180c9d8479205444206a2899fdb2a1b21b8772e5707365  $f"|sha256sum -c -
mkdir -p private
install -m600 "$f" private/vpu20_4v.mbn
sha256sum private/vpu20_4v.mbn
