#!/bin/sh
# Short-lived ARM64 binary, no activation of production MCE or DSME.
set -eu
umask 077
bb=/usr/libexec/marble-official/busybox
state(){ cat /proc/sys/kernel/random/boot_id;for unit in mce.service dsme.service sensorfwd.service marble-halium-camera.service;do
 systemctl show "$unit" -p MainPID -p Result -p NRestarts;done; pidof lipstick;pidof pulseaudio; }
echo boot=$(cat /proc/sys/kernel/random/boot_id)
old=$(state)
w=$(mktemp -d /run/marble-reading.XXXXXXXX)
trap 'cd /; rm -rf -- "$w"' EXIT
cd "$w"
tar -xf "$PROBE"
sha256sum -c SHA256SUMS
echo "0feaadc217d1a51c943677144d972d7fc7fb22f451d2da137836446d8118744e  /proc/$(pidof mce)/exe"|sha256sum -c -
echo "89ccbfccc8adb75ca94a3a705c2854010e59b5f2be4b752dab4a8ac2dc52e3f8  /proc/$(pidof dsme-server)/exe" |sha256sum -c -
echo "02a2e7fb67681d8649b09ae5329ec3006bac02f54ba627787d356b596b6f3dbe  /usr/lib64/dsme/thermalmanager.so" |sha256sum -c -
chmod 700 check-sources test-memory
"$bb" timeout -k 1 8 ./test-memory
echo "kernel_battery_dC=$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)"
"$bb" timeout -k 1 8 ./check-sources
echo "kernel_battery_dC=$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)"
[ "$old" = "$(state)" ]
echo 'production_pids=unchanged'
