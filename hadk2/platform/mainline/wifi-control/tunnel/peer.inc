# No port is bound to the production network, only the server's new namespace.
. /run/lookup.inc
stage=acl
deny_unprivileged
stage=base-dns
resolve yes underlay.test 192.0.2.1 first
resolve no proof.marble.test 198.18.45.1 absent
health(){
 awk -v step="$1" 'BEGIN{crit=0;late=0;early=0;addr=0;duplicate=0}
  /[Gg][Ll]ib-CRITICAL/{crit++;if($0~/g_hash_table_foreach: assertion/)duplicate++}
  /cannot get IPv6 network/{late++}
  /cannot get IPv4 network/{early++}
  /adding host route failed/{addr++}
  END{print "mark="step"|glib="crit"|table="duplicate"|v6="late"|v4="early"|host="addr}' cm.log
}
health initial
stage=server
[ "$(readlink /proc/self/ns/net)" = "$parent" ] && [ "$peer" -gt 1 ] && [ "$(ls /sys/class/net|sort|tr '\n' ' ')" = 'ethtrial lo ' ]
[ "$(readlink /proc/"$peer"/ns/net)" = "$other" ]
[ -z "$(ip -o link show type wireguard)" ]
remote ip link add peerwg type wireguard
remote wg set peerwg listen-port 51941 private-key /run/server.key peer "$(cat client.pub)" allowed-ips 198.18.45.2/32,fd00:45::2/128
remote ip addr add 198.18.45.1/24 dev peerwg
remote ip -6 addr add fd00:45::1/64 dev peerwg nodad
remote ip link set peerwg up
[ "$(remote wg show peerwg listen-port)" = 51941 ]
mkdir -m755 content
dd if=/dev/urandom of=content/sample bs=1024 count=16 2>/dev/null
chmod 644 content/sample
remote "$bb" dnsd -v -i 198.18.45.1 -c /run/answers >dns.log 2>&1 &
dns=$!
remote "$bb" httpd -f -p 198.18.45.1:8080 -h /run/content >http.log 2>&1 &
http=$!
sleep .3
kill -0 "$dns" && kill -0 "$http"
echo 'server=wg|endpoint=private|services=dns,http|client=connman'
stage=discover
query GetServices >services
vpn_service=$(grep -Eo '/net/connman/service/vpn_[a-zA-Z0-9_]+' services|head -1)
[ -n "$vpn_service" ] ||exit 56
api(){ db call net.connman "$vpn_service" net.connman.Service "$@"; }
report(){
 manager >inventory
 echo "state=$(grep -Eo '"State" s "(ready|idle|association|configuration|failure|disconnect)"' inventory |head -1)"
 echo "index=$(grep -Eo '"Index" i [0-9]+' inventory |head -1)"
 grep -Eo '"Nameservers" as [0-9]+ "198[.]18[.]45[.]1"|"SplitRouting" b (true|false)' inventory |head -2||:
 ip -o -4 addr show dev wg0 2>/dev/null|awk '/inet /{print "client_address="$4}'
 ip -4 route get 198.18.45.1 2>/dev/null |awk 'NR==1{for(i=2;i<NF;i++)if($i=="dev")print "path="$(i+1)}'
}
net_state(){
 ip -4 route show default |sha256sum
 ip -4 rule show|sha256sum
 ip -o -4 addr show dev ethtrial|sha256sum
}
original=$(net_state)
echo "before=idle|default_route=ethtrial"
stage=connect
sleep 1
[ -z "$(ip -6 route show default)" ] ||exit 48
rc=0
api Connect >/run/answer 2>/run/message ||rc=$?
sleep 1
state_report
report
if [ "$rc" != 0 ];then
 echo "connect_rc=$rc"
 exit 57
fi
[ "$(wg show interfaces)" = wg0 ] ||exit 58
[ "$(wg show wg0 listen-port)" = 51942 ] && [ "$(wg show wg0 peers)" = "$(cat server.pub)" ] ||exit 59
[ "$(wg show wg0 public-key)" = "$(cat client.pub)" ] ||exit 60
ip -4 route get 198.18.45.1 |grep -q 'dev wg0 ' ||exit 61
ip -4 route get 192.0.2.1 |grep -q 'dev ethtrial ' ||exit 62
echo "driver=wireguard|ports=ok|server_id=matched|client_id=matched|target=wg0|underlay=ethtrial"
health linked
stage=data
"$bb" timeout -k 1 4 "$bb" ping -c 2 -W 2 -w 3 198.18.45.1 >ping.out 2>&1||exit 63
grep -F 'packets transmitted' ping.out
wg show wg0 latest-handshakes|awk '$2>0{n++}END{print "handshake="n+0;exit(n!=1)}'
"$bb" timeout -k 1 4 "$bb" nslookup -type=a proof.marble.test 198.18.45.1 >answer.dns 2>&1||exit 64
grep -q '^Name:.*proof.marble.test' answer.dns
grep -q '^Address.*198.18.45.1' answer.dns
echo 'dns=private|matched=1'
stage=ipv6
echo "ipv6_present=$(ip -o -6 addr show dev wg0|grep -cF 'fd00:45::2/64'||:)"
echo "ipv6_route=$(ip -6 route get fd00:45::1 2>/dev/null|grep -c 'dev wg0 '||:)"
if ip -6 route get fd00:45::1 2>/dev/null|grep -q 'dev wg0 ';then
 "$bb" timeout -k 1 5 "$bb" ping6 -c 2 -W 2 -w 3 fd00:45::1 >six.log 2>&1 ||exit 70
 grep -F 'packets transmitted' six.log |sed 's/^/ipv6=/'
else exit 72;fi
stage=app-dns
basecount=$(grep -ic 'proof[.]marble[.]test' basedns.log ||:)
insidecount=$(grep -ic 'proof[.]marble[.]test' dns.log ||:)
echo "base_queries_before=$basecount|inside_before=$insidecount"
result=0
resolve yes proof.marble.test 198.18.45.1 inside ||result=$?
echo "dns_result=$result"
[ "$result" = 0 ] ||exit "$result"
stage=app-fetch
echo "base_queries_after=$(grep -ic 'proof[.]marble[.]test' basedns.log||:)|inside_after=$(grep -ic 'proof[.]marble[.]test' dns.log||:)"

chmod 755 /run
capsh --gid=100000 --groups=100000 --uid=100000 --no-new-privs --shell=/bin/sh -- -c 'exec curl --disable --noproxy "*" --ipv4 --max-time 5 --connect-timeout 3 --fail --silent http://proof.marble.test:8080/sample' >unforced
cmp -s content/sample unforced ||exit 41
echo 'app_fetch=ok|uid=100000|forced_route=0|forced_dns=0|bound=0|bytes=16384'

curl --disable --noproxy '*' --max-time 4 --connect-timeout 2 --fail --silent --interface wg0 http://198.18.45.1:8080/sample >result
cmp -s content/sample result
echo "body_equal=1|bytes=$(wc -c <result)"
remote "$bb" timeout -k 1 5 "$bb" ping -c 2 -W 2 -w 3 198.18.45.2 >back.log 2>&1 ||exit 71
grep -F 'packets transmitted' back.log|sed 's/^/reverse=/'
sleep .3
wg show wg0 transfer|awk '$2>=16384&&$3>0{n++;print "down="$2"|up="$3}END{exit n!=1}'
remote wg show peerwg transfer|awk '$3>=16384&&$2>0{n++;print "peer_down="$2"|peer_up="$3}END{exit n!=1}'
health data
stage=disconnect
api Disconnect >lastreply 2>stopmsg ||exit 65
sleep 1
report
[ -z "$(wg show interfaces)" ] && [ "$(ip -o link show|wc -l)" = 2 ]
[ "$(net_state)" = "$original" ] ||exit 67
grep -Fq '"State" s "idle"' inventory ||exit 68
health closed
stage=post-dns
resolve yes underlay.test 192.0.2.1 recovered
resolve no proof.marble.test 198.18.45.1 withdrawn
query GetServices >after.state
grep -q '"Type" s "vpn"' after.state
grep -q '"State" s "idle"' after.state
[ "$(pidof connmand)" = "$cm" ] && [ "$(pidof connman-vpnd)" = "$vpn" ]
[ ! -d /sys/class/net/wg0 ] && [ -z "$(ip -6 route show default)" ]
if ip -6 route get fd00:45::1 >/dev/null 2>&1;then exit 73;fi
echo "live=connmand,$cm|vpnd=$vpn|resolved=$(pidof systemd-resolved)|private_link_down=1"
echo "conflict=$(grep -c 'transport gone' cm.log||:)|critical=$(grep -ic 'glib-critical' cm.log||:)|late6=$(grep -ic 'cannot get ipv6 network' cm.log||:)"
echo 'disconnected=1|underlay_restore=1|wg_links=0' 
awk '/[Gg][Ll]ib-CRITICAL/ {
    if(match($0,/[a-z0-9_]+: assertion/))print "condition="substr($0,RSTART,RLENGTH)
    else print "condition=other"
}' cm.log
remote ip link del peerwg
