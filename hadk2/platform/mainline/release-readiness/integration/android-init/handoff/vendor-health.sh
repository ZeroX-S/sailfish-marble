#!/bin/sh
# Extract only documented health and power-supply diagnostics and path names.
set -eu
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
g=$(lxc-info -n android -pH)
echo "boot=$(cat /proc/sys/kernel/random/boot_id)|init=$g"
bb=/usr/libexec/marble-official/busybox
"$bb" timeout -k 1 7 taskset -c 0 nice -n 19 lxc-attach -n android --clear-env -- /system/bin/sh -s <<'EOS'
export PATH=/system/bin
for exe in /vendor/bin/hw/android.hardware.health@2.1-service /vendor/lib64/hw/android.hardware.health@2.0-impl-2.1-qti.so;do
 echo "target=$exe"
 strings "$exe"|grep -Ei '(/sys/|/dev/(kmsg|alarm|rtc)|waiting for|retry|sleep|no battery|qti.*batt|failed to|cannot find|not found|vendor\.[a-z]*batt|vendor\..*health|prop\.|ro.boot.)' | grep -v '^_Z'|cut -c1-142|head -85
done
for x in /sys/class/power_supply/*;do echo "visible=$(basename "$x")";done
nc --help 2>&1 | head -19 ||:
EOS
echo "end=$(cat /proc/sys/kernel/random/boot_id)|init=$(lxc-info -n android -pH)"
