#!/bin/sh
# Reproduce usb_moded power detection against private, regular-file inputs only.
# The original daemon, real D-Bus/systemd and ConfigFS never get control calls.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
umask 077
tr '\000' '\n' </proc/device-tree/compatible |grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
bb=/usr/libexec/marble-official/busybox
[ "$(id -u)" -eq 0 ] && [ "$(uname -r)" = 7.2.8 ]
[ -x /usr/sbin/capsh ] && [ -x "$bb" ] && [ "$(findmnt -nr -o FSTYPE --target /run)" = tmpfs ]
[ "$(awk '/^MemAvailable:/{print $2}' /proc/meminfo)" -gt 1000000 ]
sha256sum -c - <<'HASH'
43eb863f10a2b09431bfe4095326d9c0176d296b2dcf2fea82598d8f1d75380c  /usr/sbin/usb_moded
f7f987c7668013c6a5480433cebff7a5a7d3a186f588860378eeeb6bd32c33dd  /etc/usb-moded/60-marble-configfs.ini
HASH
state(){
    echo "boot=$(cat /proc/sys/kernel/random/boot_id)"
    echo "pid=$(systemctl show usb-moded -p MainPID --value)"
    echo "usb_pids=$(pidof usb_moded)"
    echo "ssh=$(systemctl is-active sshd.socket)"
    echo "udc=$(cat /sys/kernel/config/usb_gadget/g1/UDC)"
    echo "data=$(cat /sys/class/udc/a600000.usb/state)"
    echo "links=$(find /sys/kernel/config/usb_gadget/g1/configs/b.1 -type l|sort|sha256sum|cut -d' ' -f1)"
    echo "mode=$(busctl --system --auto-start=no --timeout=2 call com.meego.usb_moded /com/meego/usb_moded com.meego.usb_moded mode_request)"
    echo "failures=$(systemctl --failed --no-legend|wc -l)"
    echo "display=$(busctl --system --auto-start=no --timeout=2 call com.nokia.mce /com/nokia/mce/request com.nokia.mce.request get_display_status)"
}
base=$(mktemp -d /run/marble-psy.XXXXXXXX)
case "$base" in /run/marble-psy.????????) ;; *)exit 21;;esac
trap 'cd /; rm -rf -- "$base"' EXIT
cd "$base"
state >before;cat before
grep -Fxq 'ssh=active' before;grep -Fxq 'failures=0' before
[ "$(pidof usb_moded)" = "$(systemctl show usb-moded -p MainPID --value)" ]
src=ucsi-source-psy-pmic_glink.ucsi.01
grep -E '^POWER_SUPPLY_(NAME|TYPE|STATUS|ONLINE|PRESENT|USB_TYPE|SCOPE)=' "/sys/class/power_supply/$src/uevent" > measured
grep -Fx "POWER_SUPPLY_NAME=$src" measured
grep -Fx 'POWER_SUPPLY_ONLINE=1' measured
grep -Fx 'POWER_SUPPLY_USB_TYPE=[C] PD PD_PPS' measured
cat >view <<'VIEW'
set -eu
[ "$$" = 1 ] || exit 40
mount --make-rprivate /
r=$PWD/root
[ ! -e "$r" ] && [ ! -L "$r" ] || exit 41
mkdir -m700 "$r"
for part in bin sbin lib lib64 usr/bin usr/sbin usr/lib64;do
 mkdir -p "$r/$part"
 mount --bind "/$part" "$r/$part"
 mount -o remount,bind,ro,nodev,nosuid "$r/$part"
done
for sub in etc/modprobe.d dev tmp run/dbus run/systemd/boot-status run/systemd/users run/systemd/seats run/systemd/sessions run/systemd/system sys/class/power_supply sys/bus proc home config usr/lib/systemd var/lib/usb-moded;do mkdir -p "$r/$sub"; done
for n in null zero random urandom;do touch "$r/dev/$n";mount --bind "/dev/$n" "$r/dev/$n";done
mount -t proc -o ro,nosuid,nodev,noexec proc "$r/proc"
cp /usr/lib/systemd/libsystemd-shared-238.so "$r/usr/lib/systemd/"
cp -a /etc/usb-moded "$r/etc/"
cp /etc/sailfish-release "$r/etc/"
cp measured "$r/run/"
printf '%s\n' 'root:x:0:0:root:/root:/bin/sh' 'messagebus:x:81:81:Message Bus:/:/bin/false' >"$r/etc/passwd"
printf '%s\n' 'root:x:0:' 'messagebus:x:81:' >"$r/etc/group"
cat >"$r/run/inner" <<'INNER'
set -eu
cd /run
[ "$$" = 1 ] && [ -z "$(ls -A /home)" ]
[ ! -e /sys/class/udc ] && [ ! -e /sys/kernel/config ] && [ ! -e /dev/sda ] && [ ! -e /run/dbus/system_bus_socket ]
[ "$(ls /dev |sort|tr '\n' ' ')" = 'null random urandom zero ' ]
[ "$(awk 'NR>2{print $1}' /proc/net/dev)" = lo: ]
for part in /config /sys /run;do [ "$(stat -f -c %T "$part")" = tmpfs ] || exit 42;done
echo 'private=tmpfs|pid=1|net=lo|sysfs=0|configfs=0|nodes=4'
echo 818dcdba407549bc9ded6e6288eabd94 >/etc/machine-id
touch /run/systemd/boot-status/init-done
cat >/run/bus.conf <<'BUS'
<busconfig><type>system</type><listen>unix:path=/run/dbus/system_bus_socket</listen>
<auth>EXTERNAL</auth><policy context="default"><allow user="root"/><allow own="*"/><allow send_destination="*"/><allow receive_sender="*"/></policy></busconfig>
BUS
export DBUS_SYSTEM_BUS_ADDRESS=unix:path=/run/dbus/system_bus_socket
dbus-daemon --config-file=/run/bus.conf --fork --nopidfile
src=ucsi-source-psy-pmic_glink.ucsi.01
path=/sys/devices/platform/pmic-glink/pmic_glink.ucsi.0/power_supply/$src
mkdir -p "$path"
ln -s "$path" /sys/class/power_supply/"$src"
ln -s /sys/class/power_supply "$path/subsystem"
base=/config/usb_gadget/g1
mkdir -p "$base/functions/ecm.usb0" "$base/configs/b.1" "$base/strings/0x409"
for f in UDC idVendor idProduct strings/0x409/product strings/0x409/manufacturer strings/0x409/serialnumber functions/ecm.usb0/dev_addr functions/ecm.usb0/wceis;do touch "$base/$f";done
cat >/run/launch <<'DAEMON'
set -eu
grep -E '^Cap(Eff|Bnd|Prm):[[:space:]]+0+$' /proc/self/status |grep -c '^Cap'|grep -qx 3
echo 'privileged=0'
exec /usr/sbin/usb_moded -T -D
DAEMON
for sample in live dcp sdp absent;do
 case "$sample" in
 live) cp measured "$path/uevent";;
 dcp) sed 's/^POWER_SUPPLY_USB_TYPE=.*/POWER_SUPPLY_USB_TYPE=[DCP]/' measured > "$path/uevent";;
 sdp) sed 's/^POWER_SUPPLY_USB_TYPE=.*/POWER_SUPPLY_USB_TYPE=[SDP]/' measured > "$path/uevent";;
 absent) sed 's/^POWER_SUPPLY_ONLINE=1/POWER_SUPPLY_ONLINE=0/' measured > "$path/uevent";;
 esac
 echo "sample=$sample"
 grep -E '^POWER_SUPPLY_(USB_TYPE|ONLINE)=' "$path/uevent"
 capsh --drop=all --no-new-privs --shell=/bin/sh -- /run/launch >/run/hw 2>&1 &
 child=$!
 sleep 1
 if ! kill -0 "$child" 2>/dev/null;then
  wait "$child" || :
  tail -18 /run/hw
  exit 46
 fi
 grep -Fxq 'privileged=0' /run/hw
 grep -Ei 'charger device|umudev_charger_(online|type):|evaluate online=|unhandled power supply|cable_state:|mode_to_use:|CONFIGFS detected|forcing USB state|failed to activate charging' /run/hw|cut -c1-194 |head -22
 for m in mode_request get_target_state;do
   reply=$(busctl --system --auto-start=no --timeout=2 call com.meego.usb_moded /com/meego/usb_moded com.meego.usb_moded "$m")
   echo "reply=$m|$reply"
 done
 kill -TERM "$child"
 wait "$child" || :
 echo "stopped=$sample"
done
echo 'observations=complete|fallback=0|mode_changes_requested=0'
INNER
exec env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C chroot "$r" /bin/sh /run/inner
VIEW
rc=0
"$bb" timeout -k 2 25 unshare --mount --propagation private --net --ipc --pid --fork --kill-child sh "$base/view" || rc=$?
[ ! -e "$base/root/usr/sbin/usb_moded" ] || { trap - EXIT; exit 89; }
state >after
cat after
cmp before after
cd /
rm -rf -- "$base"
trap - EXIT
[ ! -e "$base" ]
echo "isolated_cleanup=complete|same_production=1|result=$rc"
exit "$rc"
