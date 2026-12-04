#!/bin/sh
set -eu

bb=/usr/local/libexec/marble-netboot/busybox
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
cd /marble-native-battery
test "$(cat kernel.release)" = "$(uname -r)"
"$bb" sha256sum -c SHA256SUMS >/dev/null

loader=/sys/firmware/devicetree/base/soc/qcom,msm-adsp-loader/adsp-fw-name
firmware=$(tr -d '\000' < "$loader")
test "$firmware" = adsp2.mdt
mkdir -p /lib/firmware
cp -a firmware/. /lib/firmware/
while IFS= read -r file; do
    module=$(printf '%s' "${file%.ko}" | tr '-' '_')
    if [ ! -d "/sys/module/$module" ]; then
        "$bb" insmod "modules/$file"
    fi
done < modules.load

adsp=
for node in /sys/class/remoteproc/remoteproc*/name; do
    if [ -r "$node" ] && [ "$(cat "$node")" = 3000000.remoteproc-adsp ]; then
        adsp=${node%/name}
        break
    fi
done
test -n "$adsp"
if [ "$(cat "$adsp/state")" = offline ]; then
    printf '%s\n' "$firmware" > "$adsp/firmware"
    test "$(cat "$adsp/firmware")" = "$firmware"
    if [ -d /marble-native-pd-mapper ]; then
        # The locator reads the remoteproc firmware directory at startup.
        "$bb" timeout 8 /usr/local/libexec/marble-native-audio --service-locator ||
            printf '%s\n' 'marble_native_audio=failed|stage=service-locator' >&2
    fi
    "$bb" timeout 18 /bin/sh -c 'printf "start\n" > "$1/state"' _ "$adsp"
fi
test "$(cat "$adsp/state")" = running
test "$(cat "$adsp/firmware")" = "$firmware"

supply=/sys/class/power_supply
for _ in 1 2 3 4 5; do
    if [ -r "$supply/battery/capacity" ] && [ -r "$supply/usb/online" ]; then break; fi
    sleep 1
done
test "$(cat "$supply/battery/type")" = Battery
capacity=$(cat "$supply/battery/capacity")
status=$(cat "$supply/battery/status")
voltage=$(cat "$supply/battery/voltage_now")
temp=$(cat "$supply/battery/temp")
usb=$(cat "$supply/usb/online")
test "$capacity" -ge 0
test "$capacity" -le 100
test "$voltage" -gt 0
test -n "$status"
test -n "$temp"
case "$usb" in 0|1) ;; *) exit 1 ;; esac
printf 'marble_native_battery=ready|adsp=%s|capacity=%s|status=%s|voltage_uv=%s|temperature_decic=%s|usb_online=%s\n' \
    "$firmware" "$capacity" "$status" "$voltage" "$temp" "$usb"
