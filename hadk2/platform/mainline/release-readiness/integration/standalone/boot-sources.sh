#!/bin/sh
# Only system-owned metadata, no D-Bus activation, playback or mount changes.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
tr '\000' '\n' </proc/device-tree/compatible |grep -Fxq xiaomi,marble
grep -Fxq ID=sailfishos /etc/sailfish-release
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
boot=$(cat /proc/sys/kernel/random/boot_id)
echo "boot=$boot"
echo "kernel=$(uname -r)"
bb=/usr/libexec/marble-official/busybox
rpm -q ssu-vendor-data-jolla adaptation-marble-halium-official-std droid-config-halium droid-config-halium-marble mms-engine timed-qt5
for service in mount-android droid-hal-init marble-halium-hwc2-session marble-hal-mounts marble-halium-battery marble-halium-physical-radio@wlan marble-halium-physical-radio@typec marble-halium-modem ofono connman sensorfwd usb-moded marble-dt2w marble-ir quota_nld;do
 printf 'service=%s|' "$service"
 "$bb" timeout -k 1 3 systemctl show "$service.service" -p ActiveState -p Result -p ConditionResult -p FragmentPath -p ExecMainStatus -p ActiveEnterTimestampMonotonic | tr '\n' '|'
 echo
done
for p in /android /system /vendor /apex /run/marble-hardware /run/marble-halium/mounted /var/lib/marble-halium/partitions /usr/share/halium-overlay/vendor/etc/init/vndservicemanager.rc;do
 if [ -L "$p" ];then echo "symlink=$p|$(readlink "$p")"
 elif [ -e "$p" ];then stat -c 'path=%n|kind=%F|owner=%u:%g|mode=%a' "$p"
 else echo "absent=$p";fi
done
for p in /etc/modprobe.d/90-marble-ir-quarantine.conf /etc/systemd/system/marble-ir.service.d/90-quarantine.conf /usr/libexec/marble-official/mount-android /etc/systemd/system/mount-android.service.d/99-marble-official.conf /etc/systemd/system/droid-hal-init.service.d/99-marble-official.conf /usr/share/halium-overlay/vendor/etc/init/vndservicemanager.rc;do
 if [ -f "$p" ];then sha256sum "$p";fi
done
for pkg in mms-engine timed-qt5;do
 rpm -q --qf '[%{FILENAMES}|%{FILECAPS}\n]' "$pkg" |grep -E '^/usr/(bin/timed|sbin/mms-engine)\|'
 rpm -V --noscripts "$pkg" || :
done
for p in lipstick pulseaudio;do echo "$p=$(pidof "$p" || echo inactive)";done
echo "failed=$("$bb" timeout -k 1 4 systemctl --failed --no-legend --no-pager|wc -l)"
[ "$(cat /proc/sys/kernel/random/boot_id)" = "$boot" ]
echo "end=$boot"
