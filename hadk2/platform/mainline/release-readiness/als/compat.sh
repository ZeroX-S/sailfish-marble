#!/bin/sh
set -eu
echo boot=$(cat /proc/sys/kernel/random/boot_id)
rpm -qf /usr/lib64/sensord-qt5/libalssensor-qt5.so
rpm -V --noscripts sensorfw-qt5 hybris-libsensorfw-qt5-binder qt5-qtsensors-plugin-sensorfw
systemctl cat sensorfwd.service
systemctl show sensorfwd.service -p ActiveState -p CanReload -p DropInPaths -p BindReadOnlyPaths -p MainPID
for f in /usr/lib64/libsensorfw-qt5.so.0 /usr/lib64/libsensordatatypes-qt5.so.1 /usr/lib64/libQt5Core.so.5 /usr/lib64/libQt5DBus.so.5 /usr/lib64/sensord-qt5/libalssensor-qt5.so /usr/lib64/sensord-qt5/libhybrisalsadaptor-qt5.so;do sha256sum "$f";done
awk '$6~/libalssensor-qt5[.]so/ {print $6}' /proc/$(pidof sensorfwd)/maps|sort -u
ls -dl /usr/lib64/sensord-qt5 /usr/lib/systemd/system/sensorfwd.service.d /etc/systemd/system/sensorfwd.service.d 2>/dev/null||:
command -v systemd-analyze || :
systemctl --version|head -1
cat /sys/class/backlight/ae94000.dsi.0/bl_power
for d in /var/lib/environment/sensorfwd /run/environment/sensorfwd;do [ ! -d "$d" ]||ls -1 "$d";done
