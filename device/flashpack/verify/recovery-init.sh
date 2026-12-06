#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
set -eu
bb=/fixture/busybox
$bb mount -t devtmpfs devtmpfs /dev
exec >/dev/console 2>&1
trap 'rc=$?; printf "recovery_guest_exit=%s\n" "$rc"; "$bb" poweroff -f' EXIT
$bb mount -t proc proc /proc
$bb mount -t sysfs sysfs /sys
$bb mount -t tmpfs -o mode=1777,size=1g tmpfs /tmp
$bb mount --make-rprivate /
[ "$($bb uname -r)" = 5.10.245-gki-g992742f9cdcc ] || exit 1
printf 'recovery_kernel=%s\n' "$($bb uname -r)"
label() {
    "$bb" awk -F= -v part="$1" '
        function emit() {if (label == part) print name}
        FNR == 1 {emit(); label=name=""}
        $1 == "DEVNAME" {name=$2}
        $1 == "PARTNAME" {label=$2}
        END {emit()}
    ' /sys/class/block/sd*/uevent
}
for n in $($bb seq 1 30); do
    [ -n "$(label persist 2>/dev/null)" ] && [ -n "$(label boot_a 2>/dev/null)" ] &&
        [ -n "$(label userdata 2>/dev/null)" ] && break
    $bb sleep 1
done
userdata=/dev/$(label userdata)
[ -b "$userdata" ]
[ -b "/dev/$(label boot_a)" ]
[ -b "/dev/$(label persist)" ]
state=offline
scenario=$($bb cat /fixture/scenario)
[ "$scenario" != active-mss ] || state=running
$bb mount -t tmpfs -o mode=0755 tmpfs /sys/class/remoteproc
$bb mkdir -p /sys/class/remoteproc/remoteproc0
printf '%s\n' 4080000.remoteproc-mss > /sys/class/remoteproc/remoteproc0/name
printf '%s\n' "$state" > /sys/class/remoteproc/remoteproc0/state
$bb ls -l /bin
if [ "$scenario" = happy ]; then
    $bb mount -t ext4 -o ro,noload "$userdata" /data
    package=/data/sailfish.zip
else
    package=/fixture/package.zip
fi
exec 3>&1
status=0
/fixture/update-binary 3 3 "$package" || status=$?
printf 'recovery_installer_exit=%s\n' "$status"
case "$scenario" in
    happy|skip) [ "$status" -eq 0 ] ;;
    *) [ "$status" -ne 0 ]; exit ;;
esac
for leftover in /tmp/marble-installer.*; do [ ! -e "$leftover" ]; done
printf 'recovery_cleanup=pass\n'
$bb mount -t ext4 -o ro,noload "$userdata" /inspect
hex=$($bb dd if="$userdata" bs=1 skip=1144 count=16 status=none | $bb od -An -tx1 | $bb tr -d ' \n')
[ "$hex" = 7361696c666973682d726f6f74000000 ]
[ -f /inspect/etc/marble-userdata-root ] && [ ! -e /inspect/.marble-userdata-incomplete ]
/fixture/metadata-witness
for name in marble-hal.erofs marble-hal.verity marble-hal.manifest; do
    [ "$($bb stat -c %a "/inspect/usr/share/marble-hal/$name")" = 644 ]
done
(
    cd /inspect/var/lib/marble-efs-approved-backup
    [ "$($bb stat -c %a .)" = 700 ]
    [ -f COMPLETE ] && [ "$($bb stat -c %a COMPLETE)" = 400 ]
    $bb sha256sum -c SHA256SUMS
    for item in modemst1 modemst2 fsg fsc persist; do
        [ "$($bb stat -c %a "$item")" = 400 ]
        $bb cmp -s "$item" "/dev/$(label "$item")"
    done
)
printf 'recovery_disk=pass|label=sailfish-root|marker=v5|efs=bit-identical|hal_mode=644\n'
$bb umount /inspect
