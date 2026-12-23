#!/bin/sh
# Release-related headers only; hash the complete set separately.
set -eu
export LC_ALL=C
[ "$(lxc-info -n android -pH)" = 1445 ]
[ "$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)" = 4 ]
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
[ "$(rpm -q adaptation-marble-native-aw88263s)" = adaptation-marble-native-aw88263s-0.1-11.aarch64 ]
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
bb=/usr/libexec/marble-official/busybox
"$bb" timeout -k 2 15 taskset -c 0 nice -n 19 rpm -qa --qf '%{NEVRA}|%{SHA1HEADER}\n'|sort|sha256sum
"$bb" timeout -k 2 15 taskset -c 0 nice -n 19 rpm -qa --qf '%{NAME}\t%{ARCH}\t%{EPOCHNUM}\t%{VERSION}\t%{RELEASE}\t%{SHA1HEADER}\n'|sort|sha256sum
"$bb" timeout -k 2 15 taskset -c 0 nice -n 19 rpm -qa --qf '%{NAME}\t%{ARCH}\t%{EPOCHNUM}\t%{VERSION}\t%{RELEASE}\t%{SHA1HEADER}\n'|sort|awk -F'\t' '$1~/^(adaptation-marble-|libhybris|droid-config-halium|kernel-adaptation-|harbour-audio-diagnostic|qt5-qtsensors|sensorfw|jolla-developer-mode)/{print} END{print "entries=" NR}'
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
