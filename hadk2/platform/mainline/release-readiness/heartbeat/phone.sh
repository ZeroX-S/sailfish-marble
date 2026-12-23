#!/bin/sh
# Temporary IPHB requests only. No timed events, explicit sleep, RTC file writes, playback or restarts.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
umask 077
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
[ "$(uname -r)" = 7.2.8 ]
[ -S /dev/shm/iphb ] && [ ! -e /sys/power/autosleep ] ||exit 2
[ "$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)" = 4 ] ||exit 3
[ "$(findmnt -rn -o FSTYPE --target /run)" = tmpfs ]
[ "$(rpm -q adaptation-marble-native-aw88263s)" = adaptation-marble-native-aw88263s-0.1-11.aarch64 ]
rpm -V --noscripts libiphb dsme
sha256sum -c - <<'SUM'
c746d94d90b0b307e354dbad410f1e6330ab2809f0f45dd416a0145d6547e48c  /usr/lib64/libiphb.so.0
e45874106dfdadc84285e39eaa3b7b695e44c18941f8f89cbffa73bed1554748  /usr/lib64/dsme/iphb.so
SUM
echo "8d9c5883ad9c48f29c38efd5f899c0e4fff6aa26641c2f5782fa2f3ee66dee96  $PROBE"|sha256sum -c -
d=$(pidof dsme-server)
ino=$(stat -c %i /usr/lib64/dsme/iphb.so)
awk -v i="$ino" '$2~/x/&&$5==i&&$6=="/usr/lib64/dsme/iphb.so"{n++}END{exit(n!=1)}' "/proc/$d/maps"
state(){
 cat /proc/sys/kernel/random/boot_id /sys/power/suspend_stats/success /sys/power/suspend_stats/fail
 stat -c %d:%i /dev/shm/iphb
 for p in dsme-server timed mce sensorfwd lipstick pulseaudio;do pidof "$p"||return 1;done
 systemctl show dsme -p ActiveState -p NRestarts
}
before=$(state)
work=$(mktemp -d /run/marble-iphb.XXXXXXXX)
finish(){
 rc=$?
 trap - EXIT HUP TERM INT
 rm -rf -- "$work"
 [ "$before" = "$(state)" ] ||rc=81
 echo "cleanup=$rc|display=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)"
 exit "$rc"
}
trap finish EXIT
trap 'exit 2' HUP TERM INT
cp "$PROBE" "$work/probe";chmod 711 "$work";chmod 755 "$work/probe"
echo "boot=$(cat /proc/sys/kernel/random/boot_id)|run=${work##*/}|dsme=$d"
echo "suspend_before=$(cat /sys/power/suspend_stats/success)"
/usr/libexec/marble-official/busybox timeout -k 1 17 runuser -u defaultuser -- env -i HOME=/nonexistent PATH=/usr/bin:/bin LC_ALL=C "$work/probe" "$d"
[ "$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)" = 4 ]
echo "suspend_after=$(cat /sys/power/suspend_stats/success)"
echo "sailfish_test=ready|run=${work##*/}|scope=iphb-awake|messages=2|cancelled=1|passive=1|suspend_test=0"
