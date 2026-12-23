#!/bin/sh
# All inputs here are fresh, ephemeral software test identities.
set -eu
umask 077
ulimit -c 0
cd /run
mode=$1
bb=/usr/libexec/marble-official/busybox
[ "$$" = 1 ] && [ "$(stat -f -c %T /)" = tmpfs ] && [ "$(stat -f -c %T /run)" = tmpfs ]
[ "$(ls /dev|sort|tr '\n' ' ')" = 'null random urandom zero ' ] && [ "$(ls /sys/class/net)" = lo ]
[ ! -e /run/dbus/system_bus_socket ] && [ ! -e /dev/snd ] && [ ! -e /dev/sda ] && [ -z "$(ls -A /home/defaultuser)" ]
[ "$(readlink /proc/self/ns/net)" = "$(readlink /proc/1/ns/net)" ]
echo "namespace=private|pid=1|links=lo|physical_devices=0|root=tmpfs|home=empty"
wg --version
ip link set dev lo up
[ "$(ip -o link show|wc -l)" = 1 ] && [ -z "$(ip route list)" ]
cat > /run/bus.conf <<'BUS'
<busconfig>
<type>system</type><listen>unix:path=/run/dbus/system_bus_socket</listen><auth>EXTERNAL</auth>
<policy context="default"><allow user="*"/><allow send_destination="org.freedesktop.DBus"/><allow receive_sender="*"/></policy>
<policy user="root"><allow own="net.connman"/><allow send_destination="*"/></policy>
<include>/usr/share/dbus-1/system.d/connman-vpn-dbus.conf</include>
<include>/usr/share/dbus-1/system.d/org.freedesktop.resolve1.conf</include>
</busconfig>
BUS
export DBUS_SYSTEM_BUS_ADDRESS=unix:path=/run/dbus/system_bus_socket
dbus-daemon --config-file=/run/bus.conf --fork --nopidfile
db(){ busctl --system --no-pager --timeout=3 --auto-start=no "$@"; }
manager(){ db call net.connman.vpn / net.connman.vpn.Manager GetConnections; }
vpn=
cm=
resolver=
stop_vpn(){
 if [ -n "$vpn" ];then
   kill -TERM "$vpn" 2>/dev/null||:
   wait "$vpn" ||:
   vpn=
 fi
}
stop(){
 rc=$?
 trap - EXIT TERM HUP INT
 stop_vpn
 if [ -n "$cm" ];then kill -TERM "$cm" 2>/dev/null||:;wait "$cm" ||:;fi
 if [ -n "$resolver" ];then kill -TERM "$resolver" 2>/dev/null||:;wait "$resolver" ||:;fi
 if [ "$rc" != 0 ];then
   echo "incomplete=$rc|step=$stage"
   if [ -r /run/daemon.log ];then
    awk 'tolower($0)~/fail|error|denied|invalid|unable|missing|could not|not found|cannot|permission|unknown/{n++}END{print "daemon_warnings="n+0}' /run/daemon.log
   fi
 fi
 echo "inner=$rc|mode=$mode"
 exit "$rc"
}
stage=before
trap stop EXIT
trap 'exit 93' HUP TERM INT
folder=/home/.system/var/lib/connman-vpn
chmod 755 /run/dbus
chmod 700 "$folder" /var/lib/connman-vpn
[ -z "$(ls -A "$folder")" ]
# Never pass a key in the process list or print D-Bus properties.
wg genkey > client.key
wg genkey > server.key
wg pubkey < server.key > server.pub
wg pubkey < client.key > client.pub
if cmp -s server.pub client.pub;then exit 33;fi
{
 cat <<'PROFILE'
[provider_wgmarble]
Type=WireGuard
Name=MarbleTrial
Host=192.0.2.1
Domain=marble.test
WireGuard.Address=198.18.45.2/24,fd00:45::2/64
WireGuard.DNS=198.18.45.1
WireGuard.ListenPort=51942
WireGuard.AllowedIPs=198.18.45.0/24,fd00:45::/64
WireGuard.EndpointPort=51941
WireGuard.DisableIPv6=false
PROFILE
 printf 'WireGuard.PrivateKey=';cat client.key
 printf 'WireGuard.PublicKey=';cat server.pub
} > "$folder/vpn_marble.config"
check_provider(){
 stage=service
 capsh --drop=cap_sys_time,cap_sys_boot,cap_sys_module,cap_sys_admin,cap_sys_rawio --no-new-privs --shell=/bin/sh -- -c 'exec /usr/sbin/connman-vpnd -n -p wireguard,sailfish_access' </dev/null >/run/daemon.log 2>&1 &
 vpn=$!
 for n in 1 2 3 4 5 6 7 8 9 10;do
   sleep .2
   kill -0 "$vpn" ||return 21
   if db call org.freedesktop.DBus /org/freedesktop/DBus org.freedesktop.DBus NameHasOwner s net.connman.vpn|grep -Fxq 'b true';then break;fi
 done
 [ "$(readlink /proc/"$vpn"/exe)" = /usr/sbin/connman-vpnd ] ||return 22
 grep -q '/usr/lib64/connman/plugins-vpn/wireguard.so$' "/proc/$vpn/maps" ||return 23
 echo "vpnd=$vpn|plugin=wireguard|system_bus=private"
 stage=provider
 sleep .5
 manager >inventory 2>failure ||return 24
 awk '{print "reply_type="$1"|connections="$2}' inventory
 object=$(grep -Eo '/net/connman/vpn/connection/[a-zA-Z0-9_]+' inventory |head -1)
 if [ -z "$object" ];then
  echo "paths=$(db tree --list net.connman.vpn|wc -l)"
  return 25
 fi
 grep -Fq 'MarbleTrial' inventory && grep -iq 'wireguard' inventory ||return 26
 echo "profile=found|id=local|key_output=none"
}
case "$mode" in
 inspect) check_provider;;
 stack) . /run/network.inc;check_provider;state_report;. /run/peer.inc;;
 *) exit 29;;
esac
