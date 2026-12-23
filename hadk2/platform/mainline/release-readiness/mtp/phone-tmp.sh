#!/bin/sh
# Caller transports this pinned RPM into /run. No changes to production
# packages, running services, mode permissions, ConfigFS or user files.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
[ "$(id -u)" = 0 ]
bb=/usr/libexec/marble-official/busybox
package=adaptation-marble-usb-modes
app=/usr/libexec/marble-usb/usb_moded
unit=/usr/lib/systemd/system/usb-moded.service.d/95-marble-profiles.conf
[ ! -e "$app" ] && [ ! -e "$unit" ] ||exit 20
[ "$(findmnt -rn -o FSTYPE --target "$PROBE")" = tmpfs ]
echo "a066b04efc3f77818d49fa13e9aa26aa1b228b419e16594ae4ef0603a17521ca  $PROBE" |sha256sum -c -
[ "$(rpm -qp --qf '%{NEVRA}' "$PROBE")" = "$package-0.86.0+mer71-1.aarch64" ]
[ -z "$(rpm -qp --scripts "$PROBE")" ] && [ -z "$(rpm -qp --triggers "$PROBE")" ] ||exit 21
[ "$(df -Pk /run|awk 'END{print $4}')" -gt 600000 ]
[ "$(awk '/^MemAvailable:/{print $2}' /proc/meminfo)" -gt 2300000 ]
live(){
 echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
 echo "mode_pid=$(systemctl show usb-moded -p MainPID --value)"
 echo "ssh=$(systemctl is-active sshd.socket)"
 echo "config=$(cat /sys/class/udc/a600000.usb/state)"
 echo "bound=$(cat /sys/kernel/config/usb_gadget/g1/UDC)"
 echo "mnt=$(grep -c ' functionfs ' /proc/mounts||:)"
 echo "failed=$(systemctl --failed --no-legend|wc -l)"
 for method in mode_request get_modes;do
    busctl --system --no-pager --timeout=4 call com.meego.usb_moded /com/meego/usb_moded com.meego.usb_moded "$method"
 done
 sha256sum /usr/sbin/usb_moded /etc/usb-moded/dyn-modes/*.ini
}
w=$(mktemp -d /run/marble-usb-private.XXXXXXXX)
trap 'cd /;case "$w" in /run/marble-usb-private.????????) rm -rf -- "$w";; esac' EXIT
cd "$w"
root=$w/test-root
mkdir -p "$root/var/lib/rpm"
db(){
 [ "$root" = "$w/test-root" ] && [ ! -L "$root" ] && [ "$PWD" = "$w" ] || exit 31
 [ "$(findmnt -rn -o FSTYPE --target "$root")" = tmpfs ] ||exit 32
 case "$1" in -qa|-V) ;; -e|-i) set -- "$@" --noscripts --notriggers;; *) exit 33;;esac
 "$bb" timeout -k 2 25 rpm --root "$root" --dbpath /var/lib/rpm "$@"
}
live > before
cat before
grep -Fxq 's "charging_only"' before
grep -Fxq 'failed=0' before
qf='%{NEVRA}|%{SHA1HEADER}\n'
rpm -qa --qf "$qf"|sort > initial
[ "$(wc -l < initial)" -eq 795 ]
rpm -i --test "$PROBE"
echo 'production_rpm=test-only'
rpmdb --exportdb > headers
rpmdb --root "$root" --dbpath /var/lib/rpm --importdb < headers
db -qa --qf "$qf"|sort |cmp - initial
db -i --test "$PROBE"
db -i "$PROBE"
db -V --noscripts "$package"
echo "d8ea19c0b3d5c53592ccd1b16b1f8c8a6436700bbf614461428eb2c4e2cf5d1b  $root$app" |sha256sum -c -
grep '^ExecStart=/' "$root$unit"|sed 's|/usr/libexec/marble-usb/usb_moded|/usr/sbin/usb_moded|' > command
grep '^ExecStart=/' /usr/lib/systemd/system/usb-moded.service |cmp - command
echo 'private_rpm=pass|dropin=matched'
db -e --test "$package"
db -e "$package"
db -qa --qf "$qf"|sort |cmp - initial
rpm -qa --qf "$qf"|sort |cmp - initial
[ ! -e "$root$app" ] && [ ! -e "$root$unit" ] && [ ! -e "$app" ] && [ ! -e "$unit" ] ||exit 35
live > after
cmp before after
echo 'temporary_rollback=pass|headers=795|production=unchanged|usb=unchanged'
