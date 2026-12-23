#!/bin/sh
set -eu
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
f=/usr/share/jolla-settings/pages/display/display.qml
grep -nE 'import |deviceInfo\b|DeviceInfo|adaptiveDimmingSwitch|ambientLightSensorEnabled|autoBrightnessEnabled' "$f"
sha256sum "$f"
for exe in qml qmlscene qmlscene-qt5;do command -v "$exe" ||:;done
ls /usr/lib64/qt5/plugins/platforms/ |grep -E 'minimal|offscreen'
find /usr/lib64/qt5/qml -iname '*deviceinfo*' -o -iname '*systemsettings*'|head -12
find /usr/lib64 -name 'libsystemsettings*'|head -8
ls /usr/lib64/sensord-qt5|grep -E 'tap|temperature|lid|humidity'
cat /sys/bus/spi/drivers/goodix-berlin-spi/spi0.0/power/wakeup
