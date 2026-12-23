#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
payload=/usr/share/marble-native-camera-focus
fail() { printf 'marble_camera_focus=blocked|reason=%s\n' "$1" >&2; exit 1; }
[ "$(uname -r)" = 7.2.8 ] && [ -f /run/marble-hardware ] || fail native-board
grep -Fxq ID=sailfishos /etc/sailfish-release || fail operating-system
cd "$payload"
sha256sum -s -c SHA256SUMS || fail payload-checksum
power_policy() {
 device=/sys/bus/i2c/devices/4-000c
 [ "$(basename "$(readlink "$device/driver")")" = dw9768 ] || fail power-driver
 printf '%s\n' 8000 > "$device/power/autosuspend_delay_ms" || fail power-policy
 [ "$(cat "$device/power/autosuspend_delay_ms")" = 8000 ] || fail power-policy-readback
 printf 'marble_camera_focus_power=ready|autosuspend_ms=8000|scope=main-lens\n'
}
if [ -d /sys/module/marble_focus_overlay ]; then
 [ -L /sys/bus/i2c/devices/4-000c/driver ] || fail existing-driver
 power_policy
 printf 'marble_camera_focus=ready|mode=already-attached\n'
 exit 0
fi
# The sensor notifier must discover the lens on its initial registration.
# Refuse a live sensor rebind; installation takes effect at normal boot.
[ ! -d /sys/module/ov64b40 ] || fail sensor-already-loaded
camera=/usr/share/marble-halium/camera
for module in mc videodev v4l2-async v4l2-fwnode; do
 name=$(printf '%s' "$module" | tr - _)
 if [ ! -d "/sys/module/$name" ]; then
  expected=$(awk -v p="./modules/$module.ko" '$2==p {print $1}' "$camera/SHA256SUMS")
  [ ${#expected} = 64 ] || fail dependency-manifest
  printf '%s  %s\n' "$expected" "$camera/modules/$module.ko" | sha256sum -s -c - || fail dependency-checksum
  insmod "$camera/modules/$module.ko" || fail dependency-load
 fi
done
insmod ./dw9768.ko || fail driver-load
if ! insmod ./marble-focus-overlay.ko; then
 rmmod dw9768 || :
 fail overlay-load
fi
power_policy
printf 'marble_camera_focus=ready|mode=before-sensor-registration|actuator=gt9764\n'
