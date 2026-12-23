#!/bin/sh
# Read-only: do not write /sys/power, touch RTC alarms, or call a suspend API.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
echo boot=$(cat /proc/sys/kernel/random/boot_id)
echo kernel=$(uname -r)
for f in /sys/power/state /sys/power/mem_sleep /sys/power/wake_lock /sys/power/wake_unlock /sys/power/autosleep /sys/power/pm_test /sys/power/suspend_stats/success /sys/power/suspend_stats/fail /sys/class/rtc/*/name /sys/class/rtc/*/device/power/wakeup;do
 if [ ! -e "$f" ];then echo absent="$f"; continue;fi
 case "$f" in *wake_lock|*wake_unlock) ls -l "$f";;*) echo "$f=$(cat "$f")";;esac
done
for s in mce dsme-server;do
 p=$(pidof "$s")
 echo "$s=$p"
 grep '^CapEff:' "/proc/$p/status"
done
mcetool --get-suspend-stats 2>/dev/null || :
mcetool 2>/dev/null |grep -iE 'Autosuspend policy|Display state:|Charger state:|Suspend time|Wakeup sensor:'|head -9||:
for method in get_display_status get_charger_state;do
 echo "$method=$(busctl --system --auto-start=no --timeout=3 call com.nokia.mce /com/nokia/mce/request com.nokia.mce.request "$method")"
done
for f in /proc/$(pidof mce)/exe /usr/lib64/mce/modules/display.so;do
 for text in '/sys/power/state' '/sys/power/wake_lock' '/sys/power/wake_unlock' '/sys/power/autosleep';do
  if grep -Faq "$text" "$f";then echo "binary=$f|interface=$text";fi
 done
done
for f in /sys/class/rtc/*/wakealarm /sys/class/rtc/*/device/power/wakeup;do
 [ -r "$f" ]||continue
 if [ -n "$(cat "$f")" ];then echo nonempty="$f";fi
done
journalctl -u mce -b --no-pager -o cat |grep -iE 'wakelock|suspend model|autosleep|autosuspend|suspend.*disabled'|tail -12 |cut -c1-139
