#!/bin/sh
# Disposable files, separate mount & network namespace, stopped parser name.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
umask 077
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
[ "$(uname -r)" = 7.2.8 ] && [ "$(id -u)" = 0 ] ||exit 20
[ "$(findmnt -rno FSTYPE --target /run)" = tmpfs ]
[ "$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)" -lt 350 ]
[ "$(awk '/^MemAvailable:/{print $2}' /proc/meminfo)" -gt 2800000 ]
[ "$(rpm -q adaptation-marble-native-aw88263s)" = adaptation-marble-native-aw88263s-0.1-11.aarch64 ]
[ ! -e /run/marble-halium/init-policy ] && [ ! -L /run/marble-halium/init-policy ] ||exit 21
bb=/usr/libexec/marble-official/busybox
echo "ARCHIVE_SHA  $PROBE" |sha256sum -c -
state(){
 echo "boot=$(cat /proc/sys/kernel/random/boot_id)|init=$(lxc-info -n android -pH)"
 sha256sum /usr/share/marble-halium/android.conf /run/marble-halium/android.conf
 for unit in droid-hal-init marble-halium-modem marble-official-gnss marble-halium-camera marble-halium-sensor-hal marble-halium-audio-prepare;do
  echo "owner=$unit|$(systemctl show "$unit" -p ActiveState -p NRestarts -p MainPID |tr '\n' '|')"
 done
 echo "audio11=unchanged|pulse=$(pidof pulseaudio)|lipstick=$(pidof lipstick)|mce=$(pidof mce)|sensorfwd=$(pidof sensorfwd)"
 echo "failed=$(systemctl --no-legend --failed|wc -l)"
}
before=$(state);echo "$before"
w=$(mktemp -d /run/mbl-init-trial.XXXXXXXX)
case "$w" in /run/mbl-init-trial.????????) ;;*)exit 22;;esac
finish(){
 rc=$?
 trap - EXIT HUP INT TERM
 cd /
 if [ -e "$w/trial/copy" ];then exit 81;fi
 rm -rf -- "$w" ||rc=82
 after=$(state);echo "$after"
 [ "$before" = "$after" ] ||rc=83
 [ ! -e "$w" ] && [ ! -e /run/marble-halium/init-policy ] ||rc=84
 echo "cleanup=$rc|active_namespace=unchanged"
 exit "$rc"
}
trap finish EXIT
trap 'exit 90' HUP TERM INT
cd "$w"
echo "run=$(basename "$w")"
tar -xf "$PROBE"
sha256sum -c SHA256SUMS
"$bb" timeout -k 3 36 taskset -c 0 nice -n 19 unshare --mount --net --ipc --propagation private --fork --kill-child sh ./test-prepare.sh
