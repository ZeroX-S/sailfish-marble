#!/bin/sh
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin

fail()
{
    printf 'marble_halium_battery=blocked|reason=%s\n' "$1" >&2
    exit 1
}

read -r run profile board < /marble-net/mainline-identity || fail boot-identity
[ "$profile:$board:$(uname -r)" = physical:marble:7.2.8 ] &&
    [ -s /marble-net/sidecar-root ] && [ -f /run/marble-halium-dedicated-kernel ] || fail marble-sidecar-required
assets=/usr/share/marble-halium/battery
(cd "$assets" && sha256sum -c SHA256SUMS >/dev/null && sha256sum -c kernel-module.sha256 >/dev/null) || fail module-integrity
if [ ! -d /sys/module/qcom_battmgr ]; then
    /marble-net/.watchdog/busybox insmod "$assets/qcom_battmgr.ko" || fail load-battery-module
fi
battery=/sys/class/power_supply/qcom-battmgr-bat
for attempt in $(seq 1 12); do
    [ ! -r "$battery/capacity" ] || break
    sleep 1
done
[ -r "$battery/capacity" ] && [ "$(cat "$battery/type")" = Battery ] || fail battery-supply
capacity=$(cat "$battery/capacity")
voltage=$(cat "$battery/voltage_now")
status=$(cat "$battery/status")
usb=$(cat /sys/class/power_supply/qcom-battmgr-usb/online)
[ "$capacity" -ge 0 ] && [ "$capacity" -le 100 ] && [ "$voltage" -gt 0 ] || fail invalid-battery-reading
case "$usb" in 0|1) ;; *) fail invalid-usb-reading ;; esac
printf 'marble_halium_battery=ready|run=%s|boot_id=%s|capacity=%s|status=%s|usb_online=%s\n' \
    "$run" "$(cat /proc/sys/kernel/random/boot_id)" "$capacity" "$status" "$usb"
