#!/bin/sh
# Read-only. Collect the exact trial-root and selected policy before and
# after Android progress. No property writes, slot utilities or service calls.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
tr '\000' '\n' </proc/device-tree/compatible |grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
grep -Fxq ID=sailfishos /etc/sailfish-release
b=$(cat /proc/sys/kernel/random/boot_id)
kernel=$(uname -r)
echo "boot=$b|board=marble|os=5.3.0.26|kernel=$kernel"
echo "args=$(sha256sum /proc/cmdline|cut -d' ' -f1)|dt=$(sha256sum /proc/device-tree/chosen/bootargs|cut -d' ' -f1)"
root=$(findmnt -nro FSTYPE --mountpoint /)
echo "root=$root|home_mounts=$(awk '$5=="/home"{n++} END{print n+0}' /proc/self/mountinfo)"
if [ "$kernel" != 7.2.8-marble-hadk2 ] || [ "$root" != overlay ];then
    echo 'trial=absent|reason=wrong-kernel-or-root'
    echo "end=$(cat /proc/sys/kernel/random/boot_id)"
    exit 0
fi
echo '1bb4524c9cefc27cf016fc46a020d76a64bb642d6ec0ef5cf771278e0c3b94ed  /proc/cmdline' |sha256sum -c - >/dev/null
echo '8d4edc20c0a78cab851220cb146df0e1cb182abe03f7a7065ecabc2ab4948f0e  /proc/device-tree/chosen/bootargs' |sha256sum -c - >/dev/null
[ "$(findmnt -nro FSTYPE --target /run/marble-trial)" = tmpfs ]
[ ! -e /run/marble-trial/source/marble-trial9 ] && [ ! -e /run/marble-trial/memory/upper ]
awk '$5=="/" {if ($6 !~ /(^|,)rw(,|$)/) bad=1; n++} $5=="/home"{bad=1} END{exit bad||n!=1}' /proc/self/mountinfo
for p in /dev/sda33 /dev/mapper/sailfish-root /dev/mapper/sailfish-home;do
 [ -b "$p" ] && [ "$(blockdev --getro "$p")" = 1 ]
 parts=$(stat -Lc '%t %T' "$p")
 set -- $parts
 id=$(printf '%d:%d' "0x$1" "0x$2")
 awk -v id="$id" '$3==id{found=1} END{exit found+0}' /proc/self/mountinfo
done
echo 'protect=3|direct_mounts=0'
mark=marble-ab-mark-successful.service
hold=/etc/systemd/system/$mark.d/99-offline-trial.conf
for path in /etc/marble-trial9 /run/marble-trial/selected /etc/fstab "$hold";do
 [ -f "$path" ] && [ ! -L "$path" ] && [ "$(stat -c %u:%g:%h "$path")" = 0:0:1 ]
 sha256sum "$path"
done
show(){ /usr/libexec/marble-official/busybox timeout -k 1 3 systemctl show "$1" -p "$2" --all --value; }
[ "$(show "$mark" DropInPaths)" = "$hold" ]
[ "$(show "$mark" ActiveState)" = inactive ] && [ "$(show "$mark" ExecMainStartTimestampMonotonic)" = 0 ]
[ "$(show "$mark" ConditionResult)" = no ] && [ "$(show "$mark" ConditionTimestampMonotonic)" -gt 0 ]
echo 'slot=inactive|condition=false|invoked=0'
hal=droid-hal-init.service
[ "$(show "$hal" ActiveState)" = active ] && [ "$(show "$hal" NRestarts)" = 0 ]
host=$(show "$hal" MainPID)
android=$(lxc-info -n android -pH)
[ "$host" -gt 1 ] && [ "$android" -gt 1 ]
[ "$(cat "/proc/$android/comm")" = init ]
[ "$(readlink "/proc/$android/exe")" = /system/bin/init ]
ct(){
 echo "host=$host|ticks=$(awk '{print $22}' "/proc/$host/stat")|android=$android|ticks=$(awk '{print $22}' "/proc/$android/stat")"
}
token=$(ct);echo "$token"
rpm -q --qf 'rpm=%{NEVRA}|%{SHA1HEADER}\n' kernel-adaptation-halium-marble-hadk2 adaptation-marble-init-policy \
 adaptation-marble-native-aw88263s adaptation-marble-dsme-temperature adaptation-marble-usb-modes adaptation-marble-sensorfw-als \
 droid-config-halium-marble libhybris libhybris-libEGL libhybris-libGLESv2 libhybris-libhardware libhybris-libsync libhybris-libwayland-egl
p=/usr/share/marble-init-policy
h=/run/marble-halium/hardware-policy
[ ! -L "$h" ] && [ "$(stat -c %u:%g:%a "$h")" = 0:0:700 ]
echo "80bfb042a316740c3b5e15a90812a9991436d1951d4464fb64164b9642d619db  $p/candidate.sha256"|sha256sum -c - >/dev/null
(cd "$h";sha256sum -c "$p/candidate.sha256" >/dev/null)
n=0
while read -r hash file;do
 src=$h/$file
 dst=/proc/$android/root/$file
 [ -f "$dst" ] && [ ! -L "$dst" ] && [ ! -L "$src" ]
 id=$(stat -c %d:%i "$src")
 [ "$(stat -c %d:%i "$dst")" = "$id" ]
 awk -v key="/$file" '$5==key {if($6!~/^ro(,|$)/)bad=1;count++} END{exit bad||count!=1}' "/proc/$android/mountinfo"
 [ "$(sha256sum "$dst" |cut -d' ' -f1)" = "$hash" ]
 echo "view=$file|ro=1|inode=$id|hash=$hash"
 n=$((n+1))
done < "$p/candidate.sha256"
[ "$n" = 41 ] && [ "$(ct)" = "$token" ] && [ "$(lxc-info -n android -pH)" = "$android" ]
[ "$(show "$hal" MainPID)" = "$host" ] && [ "$(show "$hal" NRestarts)" = 0 ]
echo "time=$(cut -d' ' -f1 /proc/uptime)"
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
