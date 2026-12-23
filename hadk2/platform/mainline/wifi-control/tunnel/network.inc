# All links here belong to this test's network namespace or its child.
# The peer hosts a local connectivity check plus test DNS and HTTP services.
[ "$$" = 1 ] && [ "$(stat -f -c %T /run)" = tmpfs ] && [ "$(ls /sys/class/net)" = lo ] ||exit 51
stage=namespaces
parent=$(readlink /proc/1/ns/net)
unshare --net /bin/sh -c 'echo ready >peer.ready;exec sleep 56' &
peer=$!
for t in 1 2 3 4 5 6 7 8;do [ ! -e peer.ready ]||break;sleep .1;done
[ -e peer.ready ] && [ "$peer" -gt 1 ] && [ "$(awk '{print $4}' /proc/"$peer"/stat)" = 1 ] ||exit 52
other=$(readlink /proc/"$peer"/ns/net)
[ -n "$other" ] && [ "$other" != "$parent" ] ||exit 53
remote(){
 [ "$(readlink /proc/"$peer"/ns/net)" = "$other" ] && [ "$(readlink /proc/self/ns/net)" = "$parent" ] ||return 43
 nsenter -t "$peer" -n -- "$@"
}
remote ip link set lo up
[ "$(remote ip -o link show|wc -l)" = 1 ]
stage=veth
ip link add ethtrial address 02:00:00:7b:45:02 type veth peer name underlay
ip link set underlay netns "$peer"
remote ip addr add 192.0.2.1/24 dev underlay
remote ip link set underlay up
[ "$(ip -o link show|wc -l)" = 2 ] && [ "$(remote ip -o link show|wc -l)" = 2 ] || exit 54
echo 'peers=2|initial_links=1,1|underlay=veth|physical_links=0'
mkdir -m755 web web/cgi-bin
cat > web/cgi-bin/status <<'HTTP'
#!/bin/sh
printf 'Status: 204 No Content\r\nX-ConnMan-Status: online\r\nContent-Length: 0\r\n\r\n'
HTTP
chmod 755 web/cgi-bin/status
echo 'proof.marble.test 198.18.45.1' >answers
echo 'underlay.test 192.0.2.1' >base-dns
remote "$bb" httpd -f -p 192.0.2.1:8081 -h /run/web >basehttp.log 2>&1 &
basehttp=$!
remote "$bb" dnsd -v -i 192.0.2.1 -c /run/base-dns >basedns.log 2>&1 &
basedns=$!
# Only the private machine ever sees this network. No external default gateway.
cat >/etc/connman/main.conf <<'CONF'
[General]
StorageRoot=/home/.system/var/lib
UserStorage=.local/share/system/privileged
StateDir=/run
DefaultAutoConnectTechnologies=ethernet
EnableOnlineCheck=true
Ipv4StatusUrl=http://192.0.2.1:8081/cgi-bin/status
OnlineCheckInitialInterval=1
OnlineCheckMaxInterval=3
ResolvConf=/etc/resolv.conf
NetworkInterfaceBlacklist=vmnet,vboxnet
AllowHostnameUpdates=false
AllowDomainnameUpdates=false
CONF
cat >/home/.system/var/lib/connman/ethernet_trial.config <<'CONF'
[service_trial]
Type=ethernet
MAC=02:00:00:7b:45:02
IPv4=192.0.2.2/255.255.255.0/192.0.2.1
IPv6=off
Nameservers=192.0.2.1
CONF
stage=resolved
capsh --drop=cap_sys_time,cap_sys_boot,cap_sys_module,cap_sys_admin,cap_sys_rawio --no-new-privs --shell=/bin/sh -- -c 'exec /usr/lib/systemd/systemd-resolved' >resolved.log 2>&1 &
resolver=$!
sleep .4
if ! kill -0 "$resolver" 2>/dev/null || ! db call org.freedesktop.DBus /org/freedesktop/DBus org.freedesktop.DBus NameHasOwner s org.freedesktop.resolve1|grep -Fxq 'b true';then
 head -10 resolved.log|cut -c1-140
 exit 48
fi
[ "$(readlink /etc/resolv.conf)" = /run/systemd/resolve/stub-resolv.conf ]
[ -f /etc/resolv.conf ]
echo "resolved=active|uid=$(awk '/^Uid:/{print $2}' /proc/"$resolver"/status)|pid=$resolver|stub=present"
stage=client
# No clock, boot or module privileges for either isolated service.
capsh --drop=cap_sys_time,cap_sys_boot,cap_sys_module,cap_sys_admin,cap_sys_rawio --no-new-privs --shell=/bin/sh -- -c 'exec /usr/sbin/connmand -n --nobacktrace --debug=src/plugin.c,src/provider.c' > cm.log 2>&1 &
cm=$!
query(){
 db call net.connman / net.connman.Manager "$1"
}
for t in 1 2 3 4 5 6 7 8 9 10 11 12;do
 sleep .35
 query GetProperties > net.state 2>/dev/null ||continue
 grep -Fq '"State" s "online"' net.state && break
done
state_report(){
 if query GetProperties >net.state 2>/dev/null;then
  grep -Eo '"State" s "(idle|ready|online|offline|association|disconnect|failure)"' net.state|head -1|sed 's/^/manager=/'||:
 else
  echo "manager=unavailable"
  if [ ! -d "/proc/$cm" ];then
   cr=0;wait "$cm" || cr=$?;cm=
   echo "private_manager_exit=$cr"
  else
   awk '{print "private_manager_state="$3}' /proc/"$cm"/stat
  fi
  awk '/[Cc]ritical|[Aa]ssertion|assert.*failed/{critical++}/[Ee]rror|[Ff]ail/{err++}END{print "cm_critical="critical+0"|cm_error="err+0}' cm.log
  # Limit the failure output to counts.
 fi
 if query GetServices >srv.state 2>/dev/null;then
  grep -Eo '"(State|Type)" s "[a-z]+"' srv.state|head -15|tr '\n' '|';echo
 fi
 ip -o -4 addr show dev ethtrial|awk '/inet /{print "eth_ipv4="$4}'
 echo "base6=$(ip -6 route show default|grep -c 'dev ethtrial'||:)|manager_running=$(pidof connmand||:)"
 echo "defaults=$(ip -4 route show default|wc -l)|vpnlinks=$(ip -o link show |grep -c 'wg[0-9]'||:)"
}
state_report
echo "builtin_excluded=$(grep -ci 'excluding VPN plugin' cm.log||:)|plugin_ignored=$(grep -ci 'ignoring VPN plugin' cm.log||:)|device_plugins=$(grep -ci 'ignoring' cm.log||:)|registered=$(grep -ci 'connman_provider_driver_register()' cm.log||:)"
if ! grep -Fq '"State" s "online"' net.state;then
 echo "http_alive=$(kill -0 "$basehttp" 2>/dev/null && echo yes||echo no)|dns_alive=$(kill -0 "$basedns" 2>/dev/null&&echo yes||echo no)"
 awk 'tolower($0)~/failed|error|cannot|denied|unknown|missing|not found|readonly|invalid|usage/{n++} END{print "cm_errors="n+0}' cm.log
 grep -E '^(Failed|Error|Cannot|Unknown|Unable|Invalid|/bin/sh:|/usr/sbin/|capsh:)' cm.log|head -8|cut -c1-118 ||:
 exit 55
fi
ip -o -4 addr show dev ethtrial |grep -q 'inet 192.0.2.2/24 '
ip -4 route get 192.0.2.1 |grep -q 'dev ethtrial '
echo 'connman=online|private_underlay=1|profile=static'
