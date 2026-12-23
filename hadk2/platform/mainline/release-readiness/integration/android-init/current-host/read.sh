#!/bin/sh
# Read only system-owned, reproducible launch inputs. Never query Android data.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
b=$(cat /proc/sys/kernel/random/boot_id)
echo "boot=$b|kernel=$(uname -r)|init=$(lxc-info -n android -pH)"
for unit in droid-hal-init.service marble-halium-wlan-station.service connman.service;do
 echo "unit=$unit"
 systemctl show "$unit" -p MainPID -p NRestarts -p ActiveState -p FragmentPath -p DropInPaths
done
for x in binder hwbinder vndbinder;do
 [ -c /dev/"$x" ]
 node=$(stat -Lc %t:%T /dev/"$x")
 printf 'device=%s|id=%d:%d\n' "$x" "0x${node%:*}" "0x${node#*:}"
done
for x in /etc/marble-halium/codec2-software/android.conf /etc/systemd/system/droid-hal-init.service.d/zz-marble-graphics-start.conf /run/marble-halium-sensors/sscrpcd.rc /usr/libexec/marble-official/busybox /usr/libexec/marble-official/marble-halium-hwc2/prepare-sidecar-hwc2-lxc.sh /usr/libexec/marble-official/start-android /usr/libexec/marble-startup/prepare-graphics.sh /usr/share/marble-halium/android.conf /run/marble-halium/android.conf;do
 [ -f "$x" ] && [ ! -L "$x" ] && [ "$(stat -c %u "$x")" = 0 ] ||exit 7
 echo "host=$x|meta=$(stat -c %u:%g:%a:%s "$x")|sha=$(sha256sum "$x"|cut -c1-64)"
 case "$x" in /run/*) ;; *)rpm -qf --qf 'owner=%{NEVRA}|%{SHA1HEADER}\n' "$x";;esac
 case "$x" in
  /usr/libexec/marble-official/marble-halium-hwc2/prepare-sidecar-hwc2-lxc.sh|/usr/libexec/marble-startup/prepare-graphics.sh|/usr/share/marble-halium/android.conf|/run/marble-halium/android.conf)
   [ "$(wc -c <"$x")" -lt 45000 ]
   echo "payload=$x"; base64 "$x"; echo end_payload;;
 esac
done
rpm -q --qf 'rpm=%{NEVRA}|%{SHA1HEADER}\n' adaptation-marble-halium-sensors lxc adaptation-marble-native-aw88263s
for name in /run/marble-halium/hardware-policy /usr/share/marble-init-policy /usr/libexec/marble-policy-launch;do
 [ ! -e "$name" ] && [ ! -L "$name" ] ||exit 10
done
echo "wifi=$(cat /sys/class/net/wlan0/carrier)|panel=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)|end=$(cat /proc/sys/kernel/random/boot_id)"
