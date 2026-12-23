#!/bin/bash
# Linux builder only. Three pinned, read-only loop images. No phone I/O.
set -euo pipefail
umask 077
export LC_ALL=C
[[ "$PWD" =~ ^/var/tmp/marble-kabi[.][a-zA-Z0-9]+/standalone$ && "$(pwd -P)" = "$PWD" ]]
if [ "$(id -u)" != 0 ];then
 exec sudo -n timeout -k 10 440 unshare --mount --net --pid --fork --kill-child --ipc --uts bash "$0"
fi
[ "$$" = 1 ] && [ ! -L private ] ||exit 2
mount --make-rprivate /
cd private
system=/var/lib/marble-hadk/halium-api32/donor-verified/android-rootfs.img
test ! -e partitions
for input in "$system" vendor.img odm.img;do
 [ -f "$input" ] && [ ! -L "$input" ] && [ ! -b "$input" ] ||exit 3
done
sha256sum --strict -c - <<HASH
5cb1ab226b99229d2022dbe7ed8523db14228ddabf15790db7a64d9ceafc322c  $system
93bc32789172e75f050396db526c06ca9527b5b64ba1d2d44e39db75e93a3d59  vendor.img
d15bf0ca71d23b2f5e10391eb1f18ac772140a439c710c1d152ae89257beccdc  odm.img
HASH
d=$(mktemp -d "$PWD/extract.XXXXXXXX")
mkdir "$d/mnt" "$d/trees"
for n in system vendor odm;do
 case "$n" in
 system) input=$system;type=ext4;flags=loop,ro,noload,nodev,nosuid,noexec;;
 *) input=$n.img;type=erofs;flags=loop,ro,nodev,nosuid,noexec;;
 esac
 mount -t "$type" -o "$flags" "$input" "$d/mnt"
 [[ "$(findmnt -nr -o SOURCE --mountpoint "$d/mnt")" = /dev/loop* ]]
 findmnt -nr -o OPTIONS --mountpoint "$d/mnt" |grep -E '(^|,)ro(,|$)'
 [ -z "$(find "$d/mnt" -type b -o -type c -o -type s |head -1)" ]
 mkdir "$d/trees/$n"
 cp -a "$d/mnt/." "$d/trees/$n/"
 (
  cd "$d/mnt"
  find . -type f -print0 |sort -z|xargs -r -0 sha256sum >"$d/$n.sha256"
  find . -printf '%y|%m|%U|%G|%p|%l\n'|sort >"$d/$n.meta"
 )
 python3 -I ../compare-trees.py "$d/mnt" "$d/trees/$n" "$n"
 umount "$d/mnt"
 (
  cd "$d/trees/$n"
  sha256sum --quiet --strict -c "$d/$n.sha256"
  find . -printf '%y|%m|%U|%G|%p|%l\n'|sort >"$d/$n.copy.meta"
 )
 echo "partition=$n|files=$(wc -l < "$d/$n.sha256")|entries=$(wc -l < "$d/$n.meta")|content=matched"
done
cd "$d/trees"
grep -Fxq ro.build.version.sdk=32 system/system/build.prop
grep -Fxq ro.product.vendor.device=marble vendor/build.prop
grep -Eq '^ro\.(vendor\.build\.version\.sdk|vndk\.version)=32$' vendor/build.prop
[ -x system/system/bin/init ] && [ -f vendor/etc/init/vndservicemanager.rc ] || exit 6
echo '62660bdf0112255b9f180c9d8479205444206a2899fdb2a1b21b8772e5707365  vendor/firmware/vpu20_4v.mbn' |sha256sum -c -
printf '%s\n' '5cb1ab226b99229d2022dbe7ed8523db14228ddabf15790db7a64d9ceafc322c  android-rootfs.img' '93bc32789172e75f050396db526c06ca9527b5b64ba1d2d44e39db75e93a3d59  vendor.img' 'd15bf0ca71d23b2f5e10391eb1f18ac772140a439c710c1d152ae89257beccdc  odm.img' >.verified-donor
chmod 644 .verified-donor
chmod 755 .
cd "$d"
sha256sum *.sha256 *.meta >manifests
cat manifests
mv -T trees ../partitions
echo "donor_root=verified|api=32|private=1|records=${d##*/}"
