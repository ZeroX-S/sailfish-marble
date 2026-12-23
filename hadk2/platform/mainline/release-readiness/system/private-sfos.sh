#!/bin/bash
# Builder-only. Private overlay and IPC. No mounts or configuration on the handset.
set -euo pipefail
root=${1:?provide SFOS release root}
d=$(realpath -e "$2")
mode=${3:-base}
case "$mode" in base|memory|thermal|integrated|late|corrupt|no-cpu|missing|duplicate|shutdown) ;; *) exit 2;; esac
[ "$(id -u)" = 0 ]
[ "$(uname -m)" = aarch64 ]
[ -d "$root/usr/lib64/dsme" ] && [ -f "$d/mce" ]
test "$root" = /var/lib/marble-hadk/halium-api32/release-5.3.0.26/parity-r1/root
if [ "${PRIVATE_STAGE:-0}" != 1 ];then
 tmp=$(mktemp -d /var/tmp/marble-sfos-test.XXXXXXXX)
 trap 'rm -rf -- "$tmp"' EXIT
 env PRIVATE_STAGE=1 timeout -k 4 65 unshare --mount --ipc --net --pid --kill-child --fork bash "$0" "$root" "$d" "$mode" "$tmp"
 exit
fi
[ "$$" -eq 1 ]
mount --make-rprivate /
t=$4
mkdir "$t"/{upper,work,root}
r=$t/root
mount -t overlay overlay -o "lowerdir=$root,upperdir=$t/upper,workdir=$t/work" "$r"
for sub in dev sys run tmp;do mkdir -p "$r/$sub";mount -t tmpfs -o size=16m tmpfs "$r/$sub";done
mkdir -p "$r"/{proc,dev/input,dev/shm,run/dbus,run/dsme,run/mce,tmp,var/lib/mce,sys/class/thermal,sys/class/power_supply/qcom-battmgr-bat}
for f in null zero urandom random;do touch "$r/dev/$f";mount --bind "/dev/$f" "$r/dev/$f";done
mount -t proc proc -o nosuid,nodev,noexec "$r/proc"
cp "$d/src/system/test-private.sh" "$r/run/test.sh"
cp "$d/mce" "$r/run/mce-bin"
cp "$d/src/mce/93-marble-memory.ini" "$r/run/new.ini"
[ "$(grep '^Modules=' "$r/etc/mce/10mce.ini")marble-mempsi;" = "$(grep '^Modules=' "$r/run/new.ini")" ]
[ "$(sha256sum "$r/usr/lib64/dsme/thermalmanager.so"|cut -b1-64)" = 02a2e7fb67681d8649b09ae5329ec3006bac02f54ba627787d356b596b6f3dbe ]
[ "$(sha256sum "$r/usr/sbin/dsme-server"|cut -b1-64)" = 89ccbfccc8adb75ca94a3a705c2854010e59b5f2be4b752dab4a8ac2dc52e3f8 ]
[ "$(sha256sum "$r/run/mce-bin"|cut -b1-64)" = 0feaadc217d1a51c943677144d972d7fc7fb22f451d2da137836446d8118744e ]
if [[ "$mode" != base ]];then
 cp "$d/marble-mempsi.so" "$r/usr/lib64/mce/modules/"
 cp "$r/run/new.ini" "$r/etc/mce/93-marble-memory.ini"
fi
if [[ "$mode" != base && "$mode" != memory ]];then
 cp "$d/marble-thermal.so" "$r/usr/lib64/dsme/"
 cp "$d/src/thermal/modules.conf" "$r/run/all-modules"
 if [ "$mode" = missing ];then
  rm -f "$r/usr/lib64/dsme/marble-thermal.so" "$r/usr/lib64/mce/modules/marble-mempsi.so"
 fi
fi
for x in meminfo pressure/memory;do
 mkdir -p "$r/run/fixture/$(dirname "$x")"
 touch "$r/run/fixture/$x"
 mount --bind "$r/run/fixture/$x" "$r/proc/$x"
done
chmod 1777 "$r/tmp"
# Inside this process namespace the only exposed devices are null/zero/RNG.
# Leave hardware and any external system bus outside this test.
env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C chroot "$r" /bin/sh /run/test.sh "$mode"
