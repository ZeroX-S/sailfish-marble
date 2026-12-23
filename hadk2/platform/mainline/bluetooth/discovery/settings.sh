#!/bin/sh
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
for name in /usr/share/jolla-settings/pages/bluetooth/bluetoothSettings.qml /usr/share/jolla-settings/pages/bluetooth/EnableSwitch.qml /usr/lib64/qt5/qml/Sailfish/Bluetooth/BluetoothDevicePicker.qml /usr/lib64/qt5/qml/Sailfish/Bluetooth/BluetoothNearbyDevices.qml /usr/lib64/qt5/qml/Sailfish/Bluetooth/BluetoothDeviceList.qml /usr/lib64/qt5/qml/org/kde/bluezqt/DevicesModel.qml;do
 [ -f "$name" ]||exit 39
 echo "path=$name";sha256sum "$name"
 grep -Ei 'manager|discover|adapter|systemsettings|bluez|powered|technology|nearby|DevicesModel|deviceCount|filter|roles:|sortRole|^import Conn' "$name" |cut -c1-149|head -43
done
for name in /usr/lib64/qt5/qml/org/kde/bluezqt/qmldir /usr/lib64/qt5/qml/Connman/qmldir /usr/lib64/qt5/qml/Sailfish/Bluetooth/qmldir;do
 [ ! -e "$name" ] ||head -14 "$name"
done
rpm -ql connman-qt5-declarative|grep -E 'qmldir$|[.]so$'|head -15
for n in /sys/class/bluetooth/hci0 /sys/class/rfkill/rfkill1; do echo "device=$n|realpath=$(readlink -f "$n")";done
ls -1 /sys/class/bluetooth/hci0|grep -E 'stat|power|rfkill|hci|device'
pid=$(pidof bluebinder)
for name in /proc/"$pid"/fd/*;do
 p=$(readlink "$name"||:)
 case "$p" in *hwbinder|/dev/vhci)echo "control=$p";;esac
done
for s in /sys/class/power_supply/qcom-battmgr-bat/temp /sys/class/backlight/ae94000.dsi.0/bl_power /sys/class/net/wlan0/carrier;do echo "${s##*/}=$(cat "$s")";done
