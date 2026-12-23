# Test the application's unforced resolver path and subsequent removal.
resolve(){
 expected=$1
 target=$2
 destination=$3
 testid=$4
 echo "resolve=$testid|expected=$expected"
 awk '$1=="nameserver"{if($2=="127.0.0.53"||$2=="127.0.0.1"||$2=="192.0.2.1"||$2=="198.18.45.1"||$2=="::1")print "resolver="$2;else exit 5}' /etc/resolv.conf
 result=0
 "$bb" timeout -k 1 5 capsh --gid=100000 --groups=100000 --uid=100000 --no-new-privs --shell=/bin/sh -- -c 'exec getent ahostsv4 "$1"' sh "$target" >dns.answer 2>dns.err ||result=$?
 if awk -v ip="$destination" '$1==ip {ok++} $1!=ip {unexpected++} END{exit(!ok||unexpected)}' dns.answer;then
  echo "resolved=$testid|address=matched|exit=$result"
  [ "$result" = 0 ] && [ "$expected" = yes ] ||return 50
 else
  echo "resolved=$testid|address=absent|exit=$result"
  [ "$result" = 2 ] && [ ! -s dns.answer ] && [ "$expected" = no ] ||return 51
 fi
}
deny_unprivileged(){
 rc=0
 capsh --gid=100000 --groups=100000 --uid=100000 --no-new-privs --shell=/bin/sh -- -c 'exec busctl --system --timeout=2 --no-pager --auto-start=no call net.connman.vpn / net.connman.vpn.Manager GetConnections' >untrusted 2>reason ||rc=$?
 [ "$rc" != 0 ] && [ ! -s untrusted ] && grep -Eiq 'denied|not allowed|access denied|permission|Rejected send message' reason ||return 63
 echo 'policy=ordinary_uid|manager_access=denied|secrets=0'
}
