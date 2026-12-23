#!/bin/sh
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
echo boot="$(cat /proc/sys/kernel/random/boot_id)"
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
for dir in platforms wayland-graphics-integration-client wayland-shell-integration generic;do
 p=/usr/lib64/qt5/plugins/$dir
 [ ! -d "$p" ] || find "$p" -type f -name '*.so' |sort
done
for lib in Qt5WaylandClient Qt5Gui Qt5Qml Qt5Quick Qt5Core;do
 p=/usr/lib64/lib$lib.so.5
 if [ -f "$p" ];then rpm -qf "$p";sha256sum "$p";fi
done
for f in /usr/lib64/qt5/qml/QtQuick.2/qmldir /usr/lib64/qt5/qml/Sailfish/Silica/qmldir;do
 [ ! -f "$f" ] || rpm -qf "$f"
done
