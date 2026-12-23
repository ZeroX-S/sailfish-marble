#!/system/bin/sh
# This script runs in a private copy of Android's mount namespace, retaining
# Sailfish's network namespace. A fresh read-only sysfs view uses that netns.
set -eu
bb=/dev/marble-wifi-control/busybox
"$bb" mount --make-rprivate /
"$bb" mount -t sysfs -o ro,nosuid,nodev,noexec sysfs /sys
[ -d /sys/class/net/wlan0 ]
exec /dev/marble-wifi-control/run-android-wifi "$1"
