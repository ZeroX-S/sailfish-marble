#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
fail() { printf 'marble_native_battery=blocked|reason=%s\n' "$1" >&2; exit 1; }
[ -f /run/marble-hardware ] && [ "$(uname -r)" = 7.2.8-marble-hadk2 ] || fail native-marble-required
grep -Fxq ID=sailfishos /etc/sailfish-release || fail sailfish-required
if [ ! -d /sys/module/qcom_battmgr ]; then modprobe qcom_battmgr || fail native-module; fi
battery=/sys/class/power_supply/qcom-battmgr-bat
usb=/sys/class/power_supply/qcom-battmgr-usb
for attempt in $(seq 1 40); do
 [ ! -r "$battery/capacity" ] || break
 sleep 0.25
done
[ -r "$battery/capacity" ] && [ "$(cat "$battery/type")" = Battery ] || fail no-battery
capacity=$(cat "$battery/capacity")
voltage=$(cat "$battery/voltage_now")
status=$(cat "$battery/status")
online=$(cat "$usb/online")
[ "$capacity" -ge 0 ] && [ "$capacity" -le 100 ] && [ "$voltage" -gt 0 ] || fail invalid-reading
case "$online" in 0|1) ;; *) fail invalid-usb-reading;; esac
case "$status" in Charging|Discharging|Full|'Not charging'|Unknown) ;; *) fail invalid-status;; esac
ssu-sysinfo --hw-features | grep -Fxq Feature_Battery || fail missing-battery-feature
ssu-sysinfo --hw-features | grep -Fxq Feature_USBCharging || fail missing-usb-charging-feature
printf 'marble_native_battery=ready|boot_id=%s|capacity=%s|status=%s|usb_online=%s|voltage_uv=%s|features=Battery,USBCharging\n' \
 "$(cat /proc/sys/kernel/random/boot_id)" "$capacity" "$status" "$online" "$voltage"
