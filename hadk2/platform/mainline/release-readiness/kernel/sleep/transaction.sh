#!/bin/sh
# Only the dedicated virt root has all five properties. Its lowerdir is read-only.
set -eu
tr '\000' '\n' </proc/device-tree/compatible |grep -Fxq linux,dummy-virt
grep -qw 'marble_sleep_virt=1' /proc/cmdline
[ "$(cat /sys/block/vda/serial)" = marble-sleep-lab ] && [ "$(cat /sys/block/vda/ro)" = 1 ] ||exit 80
[ ! -e /dev/kgsl-3d0 ] && [ ! -e /dev/sda ] && [ ! -e /dev/block ] && [ ! -e /run/systemd/system ] ||exit 81
[ "$(awk '$5=="/" {for(i=1;i<=NF;i++)if($i=="-")print $(i+1)}' /proc/self/mountinfo)" = overlay ]
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
[ "$(uname -r)" = 7.2.8-marble-hadk2 ]
export SYSTEMD_OFFLINE=1 LC_ALL=C
name=adaptation-marble-dsme-temperature
usb=adaptation-marble-usb-modes
cfg=/etc/dsme/modules.conf
stock=/usr/lib64/dsme/iphb.so
plugin=/usr/lib64/dsme/marble-iphb.so
execfile=/usr/libexec/marble-usb/usb_moded
dropin=/usr/lib/systemd/system/usb-moded.service.d/95-marble-profiles.conf
manifest(){ rpm -qa --qf '%{NEVRA} %{SHA1HEADER}\n' |sort; }
package=$(sha256sum /run/updated.rpm|cut -c1-64)
case "$package" in
 2c6d8dad8ad4e763d4ae022444309c47efe3474982e3c74db13c1f811ffc9e69) module=1bf05419696b66316aceee85a2e087b0a1d8e50f7ad09e78d05397b0ac793237;revision=3;;
 b9981e4c9dbb290ed4ca84b2401a934a8187db4f662c4fc2e23f6cd0f21a298d) module=711aacbd9468efd8664e4cee4932afc2883661b430139ffba82bba50ed126b7f;revision=4;;
 *) exit 85;;
esac
echo '697abc43888bc0f4a28ee8e8ba288ede6fec96b4585d16b0b4aed758895f2fcb  /run/previous.rpm
a066b04efc3f77818d49fa13e9aa26aa1b228b419e16594ae4ef0603a17521ca  /run/usb.rpm'|sha256sum -c -
case "$1" in
 upgrade)
  manifest >/run/orig
  [ "$(wc -l </run/orig)" -eq 795 ]
  [ ! -e "$plugin" ] && [ ! -e "$execfile" ] && [ ! -e "$dropin" ] || exit 82
  [ "$(rpm -q --qf '%{SHA1HEADER}' "$name")" = "$(rpm -qp --qf '%{SHA1HEADER}' /run/previous.rpm)" ]
  sha256sum "$stock" "$cfg" /usr/lib64/dsme/marble-thermal.so /usr/sbin/usb_moded /usr/lib/systemd/system/usb-moded.service /etc/usb-moded/dyn-modes/*.ini >/run/orig-sums
  cp "$cfg" /run/old-list
  rpm -U --test /run/updated.rpm /run/usb.rpm
  rpm -U /run/updated.rpm /run/usb.rpm
  rpm -V --noscripts "$name" "$usb"
  [ "$(rpm -q --qf '%{RELEASE}' "$name")" = "1.hadk2.$revision" ]
  echo "package_revision=$revision|digest=$package"
  echo "$module  $plugin" |sha256sum -c -
  [ "$(manifest|wc -l)" -eq 796 ]
  echo 'ef8336dc3d0bffe5d5bfbd775ae61f2a4ad3c480493380da7d80c28158faa9ac  /etc/dsme/modules.conf
e45874106dfdadc84285e39eaa3b7b695e44c18941f8f89cbffa73bed1554748  /usr/lib64/dsme/iphb.so
53c5eac1002b7eb78b4ef72072c7b1eb8c9ea8a5f895ded6a65a0731435c8225  /usr/lib64/dsme/marble-thermal.so
d8ea19c0b3d5c53592ccd1b16b1f8c8a6436700bbf614461428eb2c4e2cf5d1b  /usr/libexec/marble-usb/usb_moded' |sha256sum -c -
  sed 's/^marble-iphb\.so$/iphb.so/' "$cfg"|cmp - /run/old-list
  [ "$(wc -l <"$cfg")" -eq 22 ]
  echo 'upgrade=verified|before=795|after=796|loaded=0|changed_module_lines=1'
  # The real startup module is exercised with just the three tested modules.
  grep -E '^(dbusproxy|marble-iphb|dbusautoconnector)\.so$' "$cfg" > /run/only-iphb
  mount --bind /run/only-iphb "$cfg"
  [ "$(wc -l <"$cfg")" -eq 3 ]
  ;;
 rollback)
  umount "$cfg"
  rpm -V --noscripts "$name" "$usb"
  rpm -e --test "$usb"
  rpm -e "$usb"
  rpm -U --oldpackage --test /run/previous.rpm
  rpm -U --oldpackage /run/previous.rpm
  rpm -V --noscripts "$name"
  manifest |cmp - /run/orig
  sha256sum -c /run/orig-sums
  [ ! -e "$plugin" ] && [ ! -e "$execfile" ] && [ ! -e "$dropin" ] || exit 83
  echo 'rollback=verified|headers=795|hashes=9|new_files=0'
  ;;
 *)exit 84;;
esac
