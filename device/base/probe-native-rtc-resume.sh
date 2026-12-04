#!/bin/sh
set -eu

bb=/usr/local/libexec/marble-netboot/busybox
test -x "$bb"
test "$#" -eq 1
test "$(cat /proc/sys/kernel/random/boot_id)" = "$1"
rtc=/sys/class/rtc/rtc0
test -w "$rtc/wakealarm"
test -z "$(cat "$rtc/wakealarm")"
grep -qw freeze /sys/power/state
app=$("$bb" pidof lipstick)
wakeup=$(cat "$rtc/device/power/wakeup")
success_before=$(cat /sys/power/suspend_stats/success)

alarm_interrupts()
{
    awk '/pm8xxx_rtc_alarm/ {
        for (i = 2; i <= NF && $i ~ /^[0-9]+$/; i++)
            n += $i
        print n+0
        found=1
        exit
    }
    END { if (!found) exit 1 }' /proc/interrupts
}

restore()
{
    printf '0\n' > "$rtc/wakealarm" || :
    printf '%s\n' "$wakeup" > "$rtc/device/power/wakeup" || :
}
trap restore EXIT
trap 'exit 1' INT TERM

irq_before=$(alarm_interrupts)
rtc_before=$(cat "$rtc/since_epoch")
printf 'enabled\n' > "$rtc/device/power/wakeup"
printf '+10\n' > "$rtc/wakealarm"
alarm=$(cat "$rtc/wakealarm")
test "$alarm" -gt "$rtc_before"
printf 'marble_suspend=armed|alarm=%s|rtc=%s|irq_before=%s|lipstick_pid=%s\n' \
    "$alarm" "$rtc_before" "$irq_before" "$app"
printf 'freeze\n' > /sys/power/state

success_after=$(cat /sys/power/suspend_stats/success)
rtc_after=$(cat "$rtc/since_epoch")
irq_after=$(alarm_interrupts)
test "$success_after" -gt "$success_before"
test "$irq_after" -gt "$irq_before"
test "$rtc_after" -ge "$alarm"
test "$(cat /proc/sys/kernel/random/boot_id)" = "$1"
test "$("$bb" pidof lipstick)" = "$app"
printf 'marble_suspend=ready|mode=freeze|wake=pmic-rtc|elapsed=%s|suspend_count=%s|lipstick_pid=%s\n' \
    "$((rtc_after - rtc_before))" "$success_after" "$app"
