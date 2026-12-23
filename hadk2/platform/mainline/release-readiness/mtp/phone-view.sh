#!/bin/sh
# An offline mode-list query. The host's buses, UDC, configfs, external
# network, homes and device nodes are not exposed in this chroot.
set -eu
r=$PWD/test-root
[ "$$" = 1 ] && [ ! -L "$r" ] && [ -f "$r/usr/libexec/marble-usb/usb_moded" ] || exit 41
case "$r" in /run/marble-usb-private.????????/test-root) ;; *)exit 42;; esac
mount --make-rprivate /
for part in bin sbin lib lib64 usr/bin usr/sbin usr/lib64;do
 mkdir -p "$r/$part"
 mount --bind "/$part" "$r/$part"
 mount -o remount,bind,ro "$r/$part"
done
for sub in etc/modprobe.d dev tmp run/dbus run/systemd/boot-status run/systemd/users run/systemd/sessions run/systemd/seats run/systemd/system sys/class sys/bus proc home config;do mkdir -p "$r/$sub";done
for d in null zero urandom random;do touch "$r/dev/$d";mount --bind "/dev/$d" "$r/dev/$d";done
mount -t proc -o nosuid,noexec,nodev,ro proc "$r/proc"
cp /usr/lib/systemd/libsystemd-shared-238.so "$r/usr/lib/systemd/"
cp -a /etc/usb-moded "$r/etc/"
cp /etc/sailfish-release "$r/etc/"
printf '%s\n' 'root:x:0:0:root:/root:/bin/sh' 'messagebus:x:81:81:Message bus:/:/bin/false' > "$r/etc/passwd"
printf '%s\n' 'root:x:0:' 'messagebus:x:81:' > "$r/etc/group"
cat > "$r/run/private.sh" <<'INNER'
set -eu
cd /run
[ "$$" = 1 ] && [ ! -e /sys/class/udc ] && [ ! -e /config/usb_gadget ] && [ ! -e /dev/sda ] && [ ! -e /run/dbus/system_bus_socket ] ||exit 43
[ "$(ls /dev|sort|tr '\n' ' ')" = 'null random urandom zero ' ]
[ "$(awk 'NR>2{print $1}' /proc/net/dev)" = lo: ]
echo 'scope=tmpfs|net=lo|devices=4|sysfs=0|configfs=0|pid=1'
cat > /run/private.conf <<'BUS'
<busconfig><type>system</type><listen>unix:path=/run/dbus/system_bus_socket</listen>
<auth>EXTERNAL</auth><policy context="default"><allow user="root"/><allow own="*"/><allow send_destination="*"/><allow receive_sender="*"/></policy></busconfig>
BUS
export DBUS_SYSTEM_BUS_ADDRESS=unix:path=/run/dbus/system_bus_socket
echo 818dcdba407549bc9ded6e6288eabd94 >/etc/machine-id
touch /run/systemd/boot-status/init-done
dbus-daemon --config-file=/run/private.conf --fork --nopidfile
for kind in stock candidate restored;do
 case "$kind" in
  candidate) cmd=/usr/libexec/marble-usb/usb_moded;expected='developer_mode, mtp_mode, charging_only';;
  *) cmd=/usr/sbin/usb_moded;expected='developer_mode, developer_mode, mtp_mode, charging_only';;
 esac
 echo "case=$kind"
 "$cmd" -I >/run/"$kind".methods
 "$cmd" -B >/run/"$kind".policy
 cmp /run/stock.policy /run/"$kind".policy
 cmp /run/stock.methods /run/"$kind".methods
 # Synthetic state for listing modes only. No systemd manager or UDC.
 "$cmd" -T -D -f >/run/events 2>&1 &
 probe_pid=$!
 count=0
 while [ "$count" -lt 30 ];do
  if ! kill -0 "$probe_pid" 2>/dev/null;then break;fi
  if response=$(busctl --system --no-pager --timeout=2 call com.meego.usb_moded /com/meego/usb_moded com.meego.usb_moded get_modes 2>/run/query.err);then
   echo "reply=$response"
   [ "$response" = "s \"$expected\"" ]
   kill -TERM "$probe_pid"
   wait "$probe_pid" || :
   break
  fi
  count=$((count+1))
  sleep 0.1
 done
 if [ "${response:-}" != "s \"$expected\"" ];then
   cat /run/query.err || :
   tail -6 /run/events || :
   grep -Ei 'critical|fail|not found|error' /run/events |tail -10 || :
   exit 44
 fi
 unset response
done
echo 'isolated_query=pass|stock=2|candidate=1|restored=2|requests=0|policy=matched'
INNER
exec env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C chroot "$r" /bin/sh /run/private.sh
