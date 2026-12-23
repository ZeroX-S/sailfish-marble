#!/bin/sh
# Only boot metadata and public unit fields. Never isolate a target.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
b=$(cat /proc/sys/kernel/random/boot_id)
echo "boot=$b"
echo "kernel=$(uname -r)"
echo "default=$(systemctl get-default)"
echo "pid1_actdead=$(tr '\000' '\n' </proc/1/cmdline |grep -c '^--unit=actdead.target$' || :)"
echo "kernel_actdead=$(tr ' ' '\n' </proc/cmdline|grep -Ec '^(androidboot.mode=charger|systemd.unit=actdead.target|bootmode=charger)$' || :)"
echo "bootconfig=$(if [ -r /proc/bootconfig ];then echo present;else echo absent;fi)"
if [ -r /run/systemd/boot-status/bootstate ];then
 grep -E '^BOOTSTATE=(USER|ACT_DEAD|TEST)$|^SESSION_TARGET=(default|actdead-session).target$' /run/systemd/boot-status/bootstate
fi
bb=/usr/libexec/marble-official/busybox
for unit in actdead-pre.target actdead.target graphical.target initial-bootstate.service dsme.service start-user-session.service marble-halium-battery.service marble-halium-physical-radio@typec.service sshd.socket usb-moded.service;do
 printf 'unit=%s|' "$unit"
 "$bb" timeout -k 1 3 systemctl show "$unit" -p LoadState -p ActiveState -p Result -p UnitFileState -p FragmentPath -p DropInPaths |tr '\n' '|'
 echo
done
for p in /usr/lib/startup/get-initial-bootstate /usr/lib/systemd/system/actdead.target /usr/lib/systemd/system/actdead-pre.target /usr/lib/systemd/system/sshd.socket /etc/systemd/system/usb-moded.service.d/90-marble-configfs.conf /etc/systemd/system/start-user-session.service.d/95-marble-hwc2.conf /usr/lib/systemd/user/jolla-actdead-charging.service;do
 [ -f "$p" ] && sha256sum "$p" || echo "missing=$p"
done
for unit in sshd.socket usb-moded.service dsme.service;do
 path=/usr/lib/systemd/system/actdead-pre.target.wants/$unit
 echo "wants=$unit|$(readlink "$path" || :)"
done
for method in get_display_status get_charger_state get_battery_status get_battery_level;do
 echo "$method=$(busctl --auto-start=no --system --timeout=3 call com.nokia.mce /com/nokia/mce/request com.nokia.mce.request "$method")"
done
echo "usb_mode=$(busctl --auto-start=no --system --timeout=3 call com.meego.usb_moded /com/meego/usb_moded com.meego.usb_moded mode_request)"
for f in qcom-battmgr-bat/capacity qcom-battmgr-bat/status qcom-battmgr-usb/online;do echo "$f=$(cat /sys/class/power_supply/"$f")";done
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
[ "$b" = "$(cat /proc/sys/kernel/random/boot_id)" ]
