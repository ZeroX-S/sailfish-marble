#!/bin/sh
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
echo "start=$(cat /proc/sys/kernel/random/boot_id)"
echo "kernel=$(uname -r)"
echo "firmware_version=$(cat /etc/sailfish-release|grep ^VERSION_ID)"
[ "$(uname -r)" = 7.2.8 ]
rpm -qa --qf '%{NAME}\t%{ARCH}\t%{EPOCHNUM}\t%{VERSION}\t%{RELEASE}\t%{SHA1HEADER}\n'|sort|sha256sum
echo "ssu_features=$(ssu-sysinfo -f | wc -l)"
for path in /run/marble-board.* /run/marble-hybris-trial.* /run/marble-dbcheck.* /run/marble-wave11e-probe.*;do [ ! -e "$path" ] || exit 11;done
for s in sshd.socket droid-hal-init marble-halium-hwc2-session marble-halium-audio-prepare marble-halium-camera mce sensorfwd dsme;do systemctl is-active --quiet "$s";done
echo "active_services=8|temporary_dirs=0"
echo "led_classes=$(ls -1 /sys/class/leds |tr '\n' ',')"
echo "radio_class=$(ls -1 /sys/class/video4linux|grep -c '^radio[0-9]' || :)"
for path in /sys/power/autosleep /sys/power/wake_lock /sys/power/wake_unlock;do [ -e "$path" ] || echo "missing=$path";done
echo "watchdogs=$(ls /sys/class/watchdog|grep -c '^watchdog[0-9]' || :)"
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
