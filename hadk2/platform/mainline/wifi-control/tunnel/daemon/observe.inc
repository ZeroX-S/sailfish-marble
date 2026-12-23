# The caller has created an empty network namespace with a local resolver.
resolver_state() {
 phase=$1
 [ -f /run/systemd/resolve/resolv.conf ] ||return 93
 awk -v phase="$phase" '
  $1=="nameserver" {
     if($2=="192.0.2.1") base++
     else if($2=="198.18.45.1") vpn++
     else bad++
  }
  END {print "resolver_state="phase"|base="base+0"|vpn="vpn+0"|other="bad+0;
       if(bad || base!=1 || vpn!=(phase=="up")) exit 1}' /run/systemd/resolve/resolv.conf ||return 94
 if [ "$phase" = up ];then
   ip -4 route get 198.18.45.1 |grep -q 'dev wg0 ' || return 95
 fi
}
check_six() {
 /run/route-view
 echo "prefix=MBITS|connected=$(ip -6 route show dev wg0|grep -c '^fd00:45::/MBITS '||:)|metric1=$(ip -6 route show dev wg0|grep '^fd00:45::/MBITS ' |grep -c 'metric 1 '||:)|fallback=$(grep -c 'set_network_route().*network fd00:45:: .*netmask MBITS' cm.log||:)"
 ip -6 route show dev wg0|grep -q '^fd00:45::/MBITS ' ||return 96
 ip -6 route show default |awk '{print "observed6="$1"|"$2"|"$3"|"$4"|"$5"|"$6"|"$7}'
 foreign=0;adjacent=0;total=$(ip -6 route show default|wc -l)
 ip -6 route get fd00:46::1 >/dev/null 2>&1 && foreign=1
 ip -6 route get OUTSIDE >/dev/null 2>&1 && adjacent=1
 echo "scope6=split|foreign=$foreign|adjacent=$adjacent|default=$total"
}
