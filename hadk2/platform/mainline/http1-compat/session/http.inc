# Invoked only in a fresh network stack, with the two private namespace handles.
[ "$$" = 1 ] && [ "$(readlink /proc/self/ns/net)" = "$parent" ]
[ "$(ls /sys/class/net|sort|tr '\n' ' ')" = 'ethtrial lo ' ] || exit 106
[ "$(stat -f -c %T /run)" = tmpfs ] && [ "$(id -u)" = 0 ]
[ "$(cat /run/policy)" = SOUP_FORCE_HTTP1=1 ] ||exit 107
chmod 755 /run
http_role(){
 capsh --drop=all --gid=100000 --groups=100000 --uid=100000 --no-new-privs --shell=/bin/sh -- -c 'exec env -i PATH=/usr/bin:/bin LC_ALL=C HOME=/home/defaultuser "$1" /run/session fetch' sh "$(cat /run/policy)"
}
remote capsh --drop=all --gid=100000 --groups=100000 --uid=100000 --no-new-privs --shell=/bin/sh -- -c 'exec env -i PATH=/usr/bin:/bin LC_ALL=C HOME=/home/defaultuser "$1" /run/session serve' sh "$(cat /run/policy)" >http-server.log 2>&1 &
httpserver=$!
http_role >http-client.log 2>&1 &
httpclient=$!
wait_for(){
 count=0
 while ! grep -Eq "$1" "$2";do
   count=$((count+1))
   if [ "$count" -ge "$3" ] || ! kill -0 "$httpclient" 2>/dev/null || ! kill -0 "$httpserver" 2>/dev/null;then
      echo "http_step=miss|file=$2|poll=$count"
      grep -E '^(app_failure|unexpected_result|app_session|endpoint|server_get|stream_get|crossing|withdrawn_get|session_complete)=' "$2"|tail -8||:
      return 108
   fi
   sleep .1
 done
}
wait_for '^endpoint=private' http-server.log 18
wait_for '^app_session=' http-client.log 18
ap=$(sed -n 's/^app_session=\([0-9][0-9]*\)|.*/\1/p' http-client.log)
[ "$ap" -gt 1 ] && [ "$(awk '/^Uid:/{print $2}' /proc/"$ap"/status)" = 100000 ]
ticks=$(awk '{print $22}' /proc/"$ap"/stat)
grep -Eq '^CapEff:[[:space:]]+0+$' /proc/"$ap"/status
grep -q '/libsoup-3.0.so.0' /proc/"$ap"/maps
echo "http_owner=$ap|start=$ticks|cpu=0|uid=100000|caps=0|soup3=loaded"
app_request(){
 [ "$(awk '{print $22}' /proc/"$ap"/stat)" = "$ticks" ] ||return 109
 if [ "$2" = up ];then
   dd if=/dev/urandom of=/run/anonymous.bin bs=65536 count=128 2>/dev/null
   chmod 644 /run/anonymous.bin
   ref=$(sha256sum /run/anonymous.bin|cut -c1-64)
   echo "anonymous=$1|sha=$ref"
   touch "/run/request-$1"
   wait_for "^stream_get=$1[|]" http-client.log 109
   grep -Eq "^stream_get=$1[|].*sha=$ref$" http-client.log ||return 110
   grep -Fq "server_get=$1|version=1.1|size=8388608" http-server.log ||return 111
 else
   touch "/run/request-$1"
   wait_for "^withdrawn_get=$1[|]reason=unresolved" http-client.log 59
 fi
}
finish_app(){
 wait "$httpclient"
 grep -Fxq 'session_complete=1|transfers=2|negative=2' http-client.log
 [ "$(grep -c '^server_get=' http-server.log)" = 2 ]
 grep -E '^(app_session|server_get|stream_get|crossing|withdrawn_get|session_complete)=' http-client.log
 grep -E '^(endpoint|server_get)=' http-server.log
 if grep -iEq 'critical|error|warning|assertion|failed' http-server.log http-client.log;then return 112;fi
 echo "http_contract=two-rounds|all_read=16777216|no_credentials=1|media=0"
}
