#!/bin/sh
# Inspect only the MCE suspend policy. Never request a suspend.
set -eu
echo boot=$(cat /proc/sys/kernel/random/boot_id)
for service in mce dsme;do systemctl show -p MainPID -p NRestarts -p ActiveState "$service";done
mce_call(){ busctl --system --timeout=3 --auto-start=no call com.nokia.mce /com/nokia/mce/request com.nokia.mce.request "$@"; }
for method in get_suspend_stats get_charging_suspendable get_charger_state get_display_status;do
 printf 'api=%s|' "$method"; mce_call "$method"||:
done
busctl --system --timeout=3 --auto-start=no introspect com.nokia.mce /com/nokia/mce/request |grep -iE '\.get_config|\.config_get|\.get_suspend'|head -6
for f in /sys/power/wake_lock /sys/power/wake_unlock /sys/power/autosleep /sys/power/state;do
 if [ -r "$f" ];then echo present="$f";else echo absent="$f";fi
done
printf 'autosuspend_policy='
mce_call get_config s /system/osso/dsm/display/autosuspend_policy
for node in /sys/power/wait_for_fb_wake /sys/power/wait_for_fb_sleep;do if [ -e "$node" ];then echo fb=present;else echo missing="$node";fi;done
