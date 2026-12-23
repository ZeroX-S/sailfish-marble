#!/bin/sh
# Observe the existing service's DT2W settings and the associated kernel path.
# Never opens/reads evdev, changes a policy, arms an alarm or requests the display.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
tr '\000' '\n' </proc/device-tree/compatible |grep -Fxq xiaomi,marble
grep -Fxq ID=sailfishos /etc/sailfish-release
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
boot=$(cat /proc/sys/kernel/random/boot_id)
echo "boot=$boot"
echo "kernel=$(uname -r)"
mce=$(pidof mce)
case "$mce" in ''|*[!0-9]*)exit 1;;esac
echo "mce=$mce"
mcequery(){
 busctl --system --auto-start=no --timeout=3 call com.nokia.mce /com/nokia/mce/request com.nokia.mce.request "$@"
}
echo "display=$(mcequery get_display_status)"
echo "executable=$(readlink /proc/"$mce"/exe)"
awk '$6~/\/mce\/modules\/(doubletap|display|proximity|keypad)\.so$/ {print "mapped=" $6}' "/proc/$mce/maps" |sort -u
sha256sum "/proc/$mce/exe" /usr/libexec/marble-official/mce/mce /usr/lib64/mce/modules/doubletap.so /etc/systemd/system/mce.service.d/99-marble-dt2w-scale.conf
rpm -q mce adaptation-marble-halium-official-std adaptation-marble-halium-dt2w
for s in /etc/mce/91-marble-dt2w.ini /etc/mce/92-marble-dt2w-scale.ini /etc/mce/91-marble-dt2w.conf /etc/systemd/system/marble-dt2w.service.d/90-mce-policy.conf;do
 [ -f "$s" ] || continue
 sha256sum "$s"
 grep -E '^(ControlPath|EnableValue|DisableValue|ConditionPathExists|[a-zA-Z]*(Scale|DoubleTap|Gesture)[a-zA-Z]*)=' "$s" || :
done
awk '/^Modules=/{n=split($0,k,";");for(i=1;i<=n;i++)if(k[i]~/^(Modules=)?doubletap$/)print "enabled_in=" FILENAME}' /etc/mce/*.ini
for key in /system/osso/dsm/doubletap/mode /system/osso/dsm/powerkey/actions_gesture4 /system/osso/dsm/display/autosuspend_policy;do
 value=$(mcequery get_config s "$key" 2>/dev/null || :)
 echo "policy=$key|value=${value:-unavailable}"
done
target=/sys/bus/spi/drivers/goodix-berlin-spi/spi0.0
[ -d "$target" ]
echo "driver=$(readlink -f "$target")"
echo "wakeup=$(cat "$target/power/wakeup")"
for c in "$target"/wakeup/wakeup*;do
 [ -f "$c/name" ] ||continue
 echo "wake_source=$(cat "$c/name")|events=$(cat "$c/event_count")|wakes=$(cat "$c/wakeup_count")"
done
for dev in "$target"/input/input*/event*;do
 [ -d "$dev" ] || continue
 echo "touch=${dev##*/}|$(cat "$dev/../name")"
 for k in abs ev key;do echo "capability_$k=$(cat "$dev/../capabilities/$k")";done
done
awk 'tolower($0)~/goodix|gt9916/ {count=0;for(i=2;$i ~ /^[0-9]+$/;i++) count+=$i;print "irq=" $1 " device=" $NF " count=" count}' /proc/interrupts
echo "target_driver=$(readlink -f "$target/driver")"
echo "dt2w_policy=$(cat /etc/sysconfig/marble-dt2w)"
echo "ir_node=$(if [ -e /dev/lirc0 ];then echo present;else echo absent;fi)"
echo "ir_spi_module=$(if [ -d /sys/module/ir_spi ];then echo present;else echo absent;fi)"
echo "suspend_success=$(cat /sys/power/suspend_stats/success)"
echo "suspend_fail=$(cat /sys/power/suspend_stats/fail)"
echo "mce_final=$(pidof mce)"
echo "display_final=$(mcequery get_display_status)"
[ "$(pidof mce)" = "$mce" ] && [ "$(cat /proc/sys/kernel/random/boot_id)" = "$boot" ] || exit 2
echo "end=$boot"
