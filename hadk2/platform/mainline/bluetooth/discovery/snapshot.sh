#!/bin/sh
# Read-only, filter identities and all nearby device metadata on the phone.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
tr '\000' '\n' </proc/device-tree/compatible |grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
[ "$(uname -r)" = 7.2.8 ]
boot=$(cat /proc/sys/kernel/random/boot_id)
echo "boot=$boot|kernel=7.2.8|os=5.3.0.26|machine=marble"
bb=/usr/libexec/marble-official/busybox
db(){ busctl --system --auto-start=no --no-pager --timeout=2 "$@"; }
for p in adaptation-marble-halium-bluetooth adaptation-marble-native-aw88263s bluez5 connman jolla-settings-bluetooth sailfish-components-bluetooth-qt5 glib2;do
 rpm -q --qf 'header=%{NEVRA}|%{SHA1HEADER}\n' "$p" ||:
done
rpm -V --noscripts adaptation-marble-halium-bluetooth
for n in bluetooth marble-halium-bluebinder marble-halium-bluetooth-device connman ofono mce sensorfwd sshd.socket;do
 echo "unit=$n|$(systemctl show "$n" -p NRestarts -p ActiveState -p MainPID -p SubState -p Result|tr '\n' '|')"
done
for k in bluetoothd bluebinder lipstick pulseaudio sensorfwd mce;do p=$(pidof "$k"||:);[ -z "$p" ]||echo "service=$k|pid=$p|start=$(awk '{print $22}' /proc/"$p"/stat)";done
for x in /sys/class/rfkill/rfkill[0-9]*;do
 [ -e "$x" ] ||continue
 case "$(cat "$x/type")" in bluetooth|wlan) echo "rfkill=$(cat "$x/type")|soft=$(cat "$x/soft")|hard=$(cat "$x/hard")";;esac
done
for p in Powered Discovering Discoverable Pairable;do
 echo "bluez=$p|$(db get-property org.bluez /org/bluez/hci0 org.bluez.Adapter1 "$p")"
done
db call net.connman /net/connman/technology/bluetooth net.connman.Technology GetProperties |
 grep -Eo '"(Powered|Connected|Tethering)" b (true|false)'|sort|sed 's/^/technology=/'
db call net.connman / net.connman.Manager GetProperties |grep -Eo '"OfflineMode" b (true|false)' ||:
"$bb" timeout -k 1 4 runuser -u defaultuser -- env -i PATH=/usr/bin:/bin LC_ALL=C XDG_RUNTIME_DIR=/run/user/100000 busctl --system --no-pager --timeout=2 --auto-start=no get-property org.bluez /org/bluez/hci0 org.bluez.Adapter1 Powered |sed 's/^/user_power=/'
db tree --list org.bluez | awk '/^\/org\/bluez\/hci[0-9]+$/{h++}/^\/org\/bluez\/hci0\/dev_[0-9A-F_]+$/{p++}END{print "adapters="h+0"|device_objects="p+0}'
for p in /usr/lib64/libgio-2.0.so.0 /usr/lib64/libglib-2.0.so.0 /usr/lib64/libgobject-2.0.so.0;do
 sha256sum "$p"
done
for foo in /sys/class/bluetooth/hci0/statistics/*;do [ ! -r "$foo" ] || echo "counter=${foo##*/}";done
for n in python3 gdbus bluetoothctl connmanctl;do command -v "$n" ||:;done
echo "state=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)|wifi=$(cat /sys/class/net/wlan0/carrier)|temp=$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)|failed=$(systemctl --failed --no-legend|wc -l)"
awk '/^MemAvailable:/{print "mem_kib=" $2}' /proc/meminfo
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
