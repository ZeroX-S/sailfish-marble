#!/bin/sh
# Installed UI and Bluetooth HAL capabilities only. No paired device data.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
for p in kf5bluezqt-bluez5 kf5bluezqt-bluez5-declarative connman-qt5 connman-qt5-declarative bluez5-obexd bluez5-configs-mer glib2; do
 rpm -q --qf 'pkg=%{NEVRA}|%{SHA1HEADER}\n' "$p"
done
rpm -V --noscripts kf5bluezqt-bluez5 kf5bluezqt-bluez5-declarative jolla-settings-bluetooth sailfish-components-bluetooth-qt5 bluez5-configs-mer
rpm -ql kf5bluezqt-bluez5-declarative jolla-settings-bluetooth sailfish-components-bluetooth-qt5|grep -E 'qml$|qmldir$|[.]so$'|head -46
for f in $(rpm -ql jolla-settings-bluetooth sailfish-components-bluetooth-qt5 |grep -E '[.]qml$');do
 if grep -Eq '([Dd]iscovery|[Dd]iscovering|[Ss]etPowered)' "$f";then
  echo "qml=$f"
  grep -Ei '^(import.*(blue|connman)|.*(startDiscovery|stopDiscovery|[Dd]iscovering|[Dd]iscoveryMode|[Dd]iscoveryAgent))' "$f" |head -15|cut -c1-151
 fi
done
rpm -ql adaptation-marble-halium-bluetooth|grep -E 'service$|bluebinder$|[.]ko$'
for m in marble_btpower bluetooth hci_vhci rfcomm bnep; do
 if [ -d "/sys/module/$m" ];then echo "driver=$m|refs=$(cat /sys/module/"$m"/refcnt 2>/dev/null||:)";fi
done
for n in /sys/class/rfkill/rfkill[0-9]*;do echo "class=${n##*/}|type=$(cat "$n/type")";done
for k in /sys/class/bluetooth/hci0 /sys/class/bluetooth/hci0/device;do [ -d "$k" ] ||continue; ls "$k" |grep -E 'stat|[rt]x|counter|power|hci|error' |head -9;done
owner(){
 /usr/libexec/marble-official/busybox timeout -k 1 5 runuser -u defaultuser -- env -i PATH=/usr/bin:/bin LC_ALL=C XDG_RUNTIME_DIR=/run/user/100000 busctl --system --no-pager --timeout=2 --auto-start=no "$@"
}
owner call net.connman /net/connman/technology/bluetooth net.connman.Technology GetProperties |grep -Eo '"(Powered|Connected|Tethering)" b (true|false)'
owner call org.bluez / org.freedesktop.DBus.ObjectManager GetManagedObjects |awk '{for (i=1;i<=NF;i++)if($i=="\"org.bluez.Device1\"")n++;else if($i=="\"org.bluez.Adapter1\"")h++;else if($i=="\"org.bluez.NetworkServer1\"")net++} END{print "user_adapters="h+0"|device_objects="n+0"|network_profile="net+0}'
echo "panel=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)|end=$(cat /proc/sys/kernel/random/boot_id)"
