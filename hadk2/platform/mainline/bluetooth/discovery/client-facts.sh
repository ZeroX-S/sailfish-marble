#!/bin/sh
# Only packaged surface symbols and local setting defaults.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
bb=/usr/libexec/marble-official/busybox
for file in /usr/lib64/qt5/qml/org/kde/bluezqt/libbluezqtextensionplugin.so /usr/lib64/libKF5BluezQt.so.5.112.0;do
 sha256sum "$file"
 "$bb" strings "$file" | grep -E '^(setPairable|pairable|pairableChanged|isPairable|setDiscoverable|isDiscoverable|discoverable|discovering)$' ||:
done
for f in /etc/bluetooth/main.conf /etc/bluetooth/main.conf.d/*.conf;do
 [ ! -f "$f" ]||grep -E '^(DiscoverableTimeout|PairableTimeout|AlwaysPairable|AutoEnable|JustWorksRepairing|ControllerMode|FastConnectable) ?=' "$f"||:
done
for prop in Powered Pairable Discoverable Discovering;do echo "$prop=$(busctl --system --auto-start=no --no-pager --timeout=2 get-property org.bluez /org/bluez/hci0 org.bluez.Adapter1 "$prop")";done
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
