#!/bin/sh
set -eu
expected_boot=${1:?boot id}
mode=${2:---check}
case "$mode" in --check|--run) ;; *) exit 2;; esac
[ "$(cat /proc/sys/kernel/random/boot_id)" = "$expected_boot" ]
[ "$(uname -r)" = 7.2.8 ]
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
base=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
clock=$base/deep-touch-clock
bb=/usr/libexec/marble-official/busybox
rtc=/sys/class/rtc/rtc0
usb=/sys/class/power_supply/qcom-battmgr-usb/online
dwc=/sys/bus/platform/devices/a600000.usb/power/runtime_status
stats=/sys/power/suspend_stats
connector=/sys/class/drm/card1-DSI-1
[ -x "$clock" ] && [ -x "$bb" ]
[ "$(cat /sys/class/input/event2/device/name)" = 'Goodix Berlin Capacitive TouchScreen' ]
grep -Fq '[deep]' /sys/power/mem_sleep
[ "$(cat "$rtc/device/power/wakeup")" = enabled ]
[ -z "$(cat "$rtc/wakealarm")" ]
[ "$(cat /sys/bus/spi/devices/spi0.0/power/wakeup)" = enabled ]
[ -z "$(pidof jolla-camera || :)" ]
[ -n "$(pidof lipstick)" ]
for service in mce.service marble-halium-modem.service marble-official-ims.service; do systemctl is-active --quiet "$service"; done
mce() { method=$1; shift; dbus-send --system --reply-timeout=2500 --print-reply --dest=com.nokia.mce /com/nokia/mce/request "com.nokia.mce.request.$method" "$@"; }
policy=string:/system/osso/dsm/display/autosuspend_policy
old_policy=$(mce get_config "$policy" | awk '/variant/ {print $NF; exit}')
case "$old_policy" in 0|1|2|3) ;; *) exit 1;; esac
"$clock" --observe 1
printf 'deep_touch_readiness=ready|boot_id=%s|usb_online=%s|dwc=%s|autosuspend_policy=%s|rtc_alarm=empty|finger_input=readonly\n' "$expected_boot" "$(cat "$usb")" "$(cat "$dwc")" "$old_policy"
[ "$mode" = --run ] || exit 0
irq_count() { awk -v name="$1" '$NF==name {for(i=2;$i ~ /^[0-9]+$/;++i)c+=$i;print c+0}' /proc/interrupts; }
alarm_armed=0
observer=
cleanup() {
 rc=$?
 trap - EXIT HUP INT TERM
 if [ "$alarm_armed" = 1 ]; then printf '0\n' > "$rtc/wakealarm" || rc=1; fi
 if [ -n "$observer" ]; then kill "$observer" 2>/dev/null || :; wait "$observer" 2>/dev/null || :; fi
 mce set_config "$policy" "variant:int32:$old_policy" >/dev/null 2>&1 || rc=1
 mce req_display_state_off >/dev/null 2>&1 || rc=1
 printf 'deep_touch_cleanup=complete|rtc_alarm=%s|autosuspend_policy=%s|exit=%s\n' "$(cat "$rtc/wakealarm")" "$old_policy" "$rc"
 exit "$rc"
}
trap cleanup EXIT
trap 'exit 124' HUP INT TERM
mce set_config "$policy" variant:int32:0 | grep -q 'boolean true'
mce req_display_state_off >/dev/null
for n in $(seq 1 12); do [ "$(cat "$connector/dpms")" != Off ] || break; sleep 0.25; done
[ "$(cat "$connector/dpms")" = Off ]
printf 'deep_touch=armed|wait_for=physical-usb-unplug|deadline_seconds=90|finger_doubletap_after_unplug_seconds=15|rtc_backup_seconds=28\n'
for n in $(seq 1 90); do [ "$(cat "$usb")" != 0 ] || break; sleep 1; done
[ "$(cat "$usb")" = 0 ] || { printf 'deep_touch=blocked|reason=no-usb-unplug\n'; exit 1; }
for n in $(seq 1 10); do [ "$(cat "$dwc")" != suspended ] || break; sleep 0.5; done
[ "$(cat "$dwc")" = suspended ] || { printf 'deep_touch=blocked|reason=usb-controller-not-suspended|runtime=%s\n' "$(cat "$dwc")"; exit 1; }
[ "$(cat "$connector/dpms")" = Off ]
lipstick=$(pidof lipstick)
mce_pid=$(pidof mce)
before_success=$(cat "$stats/success")
before_fail=$(cat "$stats/fail")
before_irq=$(irq_count goodix-berlin)
before_rtc_irq=$(irq_count pm8xxx_rtc_alarm)
before_time=$("$clock")
now=$(cat "$rtc/since_epoch")
alarm=$((now + 28))
printf '%s\n' "$alarm" > "$rtc/wakealarm"
alarm_armed=1
[ "$(cat "$rtc/wakealarm")" = "$alarm" ]
"$clock" --observe 42 > "$base/physical-input.log" 2>&1 &
observer=$!
# Do not suspend before the non-grabbing observer is ready.
for n in $(seq 1 20); do grep -Fq 'physical_touch_observer=armed' "$base/physical-input.log" && break; sleep 0.05; done
grep -Fq 'physical_touch_observer=armed' "$base/physical-input.log"
printf 'deep_touch=entering|alarm=%s|goodix_irq=%s|rtc_irq=%s\n' "$alarm" "$before_irq" "$before_rtc_irq"
rc=0
if count=$("$bb" timeout 4 cat /sys/power/wakeup_count) && printf '%s\n' "$count" > /sys/power/wakeup_count; then
 printf 'mem\n' > /sys/power/state || rc=$?
else rc=1; fi
after_time=$("$clock")
after_success=$(cat "$stats/success")
after_fail=$(cat "$stats/fail")
after_irq=$(irq_count goodix-berlin)
after_rtc_irq=$(irq_count pm8xxx_rtc_alarm)
after_epoch=$(cat "$rtc/since_epoch")
sleep_ms=$((after_time-before_time))
printf 'deep_touch=returned|status=%s|sleep_ms=%s|success_delta=%s|fail_delta=%s|goodix_irq_delta=%s|rtc_irq_delta=%s|rtc_remaining_seconds=%s\n' "$rc" "$sleep_ms" "$((after_success-before_success))" "$((after_fail-before_fail))" "$((after_irq-before_irq))" "$((after_rtc_irq-before_rtc_irq))" "$((alarm-after_epoch))"
for name in last_failed_dev last_failed_errno last_failed_step; do printf '%s=%s\n' "$name" "$(cat "$stats/$name")"; done
dmesg | grep -E 'PM: suspend (entry|exit)|Abort:|not prepared for power transition' | tail -15 || :
sleep 0.5
cat "$base/physical-input.log"
[ "$rc" = 0 ] && [ "$sleep_ms" -ge 8000 ] && [ "$after_success" -eq "$((before_success+1))" ]
[ "$after_irq" -gt "$before_irq" ] && [ "$after_rtc_irq" -eq "$before_rtc_irq" ] && [ "$after_epoch" -lt "$alarm" ]
grep -Fq 'physical_touch_wake=observed' "$base/physical-input.log"
grep -Fq 'physical_touch_gesture=observed|gesture=4' "$base/physical-input.log"
[ "$(cat /proc/sys/kernel/random/boot_id)" = "$expected_boot" ]
[ "$(pidof lipstick)" = "$lipstick" ] && [ "$(pidof mce)" = "$mce_pid" ]
for n in $(seq 1 12); do [ "$(cat "$connector/dpms")" != On ] || break; sleep 0.25; done
[ "$(cat "$connector/dpms")" = On ]
printf 'deep_touch=ready|wake=physical-goodix-doubletap|mode=deep|sleep_ms=%s|same-boot=yes|same-mce=yes|same-lipstick=yes\n' "$sleep_ms"
