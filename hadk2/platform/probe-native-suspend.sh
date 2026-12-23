#!/bin/sh
set -eu

# Start locally on the phone, with output going to a file that survives USB removal.
test "$#" -eq 2
test "$(cat /proc/sys/kernel/random/boot_id)" = "$1"
grep -Fqx VERSION_ID=5.3.0.22 /etc/sailfish-release
clock=$2
test -x "$clock"
bb=/usr/local/libexec/marble-netboot/busybox
rtc=/sys/class/rtc/rtc0
usb=/sys/class/power_supply/usb/online
role=/sys/class/usb_role/a600000.ssusb-role-switch/role
dwc=/sys/bus/platform/devices/a600000.dwc3/power/runtime_status
connector=/sys/class/drm/card0-DSI-1
stats=/sys/power/suspend_stats

test "$(cat "$usb")" = 1
grep -Fq '[deep]' /sys/power/mem_sleep
test "$(cat "$rtc/device/power/wakeup")" = enabled
test -z "$(cat "$rtc/wakealarm")"

export DBUS_SYSTEM_BUS_ADDRESS=unix:path=/run/dbus/system_bus_socket
policy=string:/system/osso/dsm/display/autosuspend_policy

mce()
{
    method=$1
    shift
    dbus-send --system --reply-timeout=2000 --print-reply --dest=com.nokia.mce \
        /com/nokia/mce/request "com.nokia.mce.request.$method" "$@"
}

rtc_interrupts()
{
    awk '$NF == "pm8xxx_rtc_alarm" {
        for (i = 2; $i ~ /^[0-9]+$/; ++i) count += $i
        print count + 0
    }' /proc/interrupts
}

old_policy=$(mce get_config "$policy" | awk '/variant/ {print $NF; exit}')
test -n "$old_policy"
old_display=$(mce get_display_status | awk -F'"' '/string/ {print $2; exit}')
alarm_armed=
cleanup()
{
    if [ -n "$alarm_armed" ]; then printf '0\n' > "$rtc/wakealarm" || :; fi
    if [ "$old_display" = on ] || [ "$old_display" = dim ]; then
        mce req_display_state_on >/dev/null 2>&1 || :
    fi
    mce set_config "$policy" "variant:int32:$old_policy" >/dev/null 2>&1 || :
}
trap cleanup EXIT
trap 'exit 1' INT TERM
mce set_config "$policy" variant:int32:0 | grep -q 'boolean true'

printf 'marble_deep_suspend=armed|wait_for=physical-usb-removal|boot_id=%s\n' "$1"
for _ in $("$bb" seq 1 90); do
    if [ "$(cat "$usb")" = 0 ] &&
        { [ "$(cat "$role")" != device ] || [ "$(cat "$dwc")" = suspended ]; }; then
        break
    fi
    sleep 1
done
if [ "$(cat "$usb")" != 0 ] ||
    { [ "$(cat "$role")" = device ] && [ "$(cat "$dwc")" != suspended ]; }; then
    printf 'marble_deep_suspend=blocked|reason=usb-controller-active|role=%s|runtime=%s\n' \
        "$(cat "$role")" "$(cat "$dwc")"
    exit 1
fi

pid=$("$bb" pidof lipstick)
mce req_display_state_off >/dev/null
for _ in 1 2 3 4 5; do
    if [ "$(cat "$connector/dpms")" = Off ]; then break; fi
    sleep 0.5
done
test "$(cat "$connector/dpms")" = Off
test -z "$(cat "$rtc/wakealarm")"
before_success=$(cat "$stats/success")
before_irq=$(rtc_interrupts)
test -n "$before_irq"
before_time=$("$clock")
now=$(cat "$rtc/since_epoch")
alarm=$((now + 14))
printf '%s\n' "$alarm" > "$rtc/wakealarm"
alarm_armed=1
test "$(cat "$rtc/wakealarm")" = "$alarm"
printf 'marble_deep_suspend=entering|alarm=%s|role=%s|runtime=%s|rtc_irq=%s\n' \
    "$alarm" "$(cat "$role")" "$(cat "$dwc")" "$before_irq"

rc=0
# Preserve the kernel's wakeup-count handshake so an event during preparation
# can abort entry instead of being lost between preparation and suspend.
if count=$("$bb" timeout 3 cat /sys/power/wakeup_count) &&
    printf '%s\n' "$count" > /sys/power/wakeup_count; then
    printf 'mem\n' > /sys/power/state || rc=$?
else
    rc=1
fi

after_success=$(cat "$stats/success")
after_irq=$(rtc_interrupts)
sleep_ms=$(($("$clock") - before_time))
printf 'marble_deep_suspend=returned|status=%s|sleep_ms=%s|success_delta=%s|rtc_irq_delta=%s\n' \
    "$rc" "$sleep_ms" "$((after_success - before_success))" "$((after_irq - before_irq))"
dmesg | grep -E 'PM: suspend (entry|exit)|Abort:|not prepared for power transition' | tail -12 || :
for name in last_failed_dev last_failed_errno last_failed_step; do
    printf '%s=%s\n' "$name" "$(cat "$stats/$name")"
done
test "$rc" -eq 0
test "$after_success" -eq "$((before_success + 1))"
test "$after_irq" -eq "$((before_irq + 1))"
test "$sleep_ms" -ge 8000
test "$(cat /proc/sys/kernel/random/boot_id)" = "$1"
test "$("$bb" pidof lipstick)" = "$pid"
printf 'marble_deep_suspend=ready|wake=pmic_rtc|lipstick_pid=%s\n' "$pid"
