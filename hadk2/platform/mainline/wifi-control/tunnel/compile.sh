#!/bin/sh
# Native single-job build in a dedicated CPU0 RAM sandbox. No real network.
set -eu
cd /build
ulimit -v 170000
ulimit -t 15
ulimit -c 0
export SOURCE_DATE_EPOCH=1797552000 MAKEFLAGS=-j1 OMP_NUM_THREADS=1 OMP_THREAD_LIMIT=1
[ -z "$(ls -A /home)" ] && [ -z "$(ls -A /sys)" ] && [ ! -e /dev/sda ] && [ ! -e /run/dbus/system_bus_socket ]
[ "$(awk 'NR>2{print $1}' /proc/net/dev)" = lo: ]
[ "$(grep -Ec '^Cap(Eff|Bnd|Prm):[[:space:]]+0+$' /proc/self/status)" = 3 ]
grep -Eq 'Cpus_allowed_list:[[:space:]]+0$' /proc/self/status
echo "build=route-plugin|units=2|jobs=1|cpu=0|caps=0|isolation=tmpfs"
echo '3af5783f66b7e734fa6d994ba6dc3de7d0d9a3228cb0ef673da2f7bc7f13146d  /usr/sbin/connmand'|sha256sum -c -
gcc -dumpfullversion
for name in vpn gresolv;do
 sleep 1
 echo "compile=$name"
 gcc -fPIC -O1 -g0 -fvisibility=hidden -fstack-protector-strong -D_FORTIFY_SOURCE=2 \
  -Wall -Wextra -Wno-unused-parameter -Wno-sign-compare -Werror=implicit-function-declaration -Werror=incompatible-pointer-types \
  -DVERSION=CONNMAN_VERSION -DSYSTEMD_RESOLVED_DNS_BACKEND -DDNS_BACKEND_V4='"127.0.0.53"' \
  -I. -I./gweb -I/usr/include/connman -I/usr/include/glib-2.0 -I/usr/lib64/glib-2.0/include \
  -I/usr/include/dbus-1.0 -I/usr/lib64/dbus-1.0/include -c "$name.c" -o "$name.o"
done
sleep 1
gcc -shared -Wl,-z,now,-z,relro,-soname,marble_vpn.so -o marble_vpn.so vpn.o gresolv.o \
 -l:libdbus-1.so.3 -l:libglib-2.0.so.0 -l:libresolv.so.2
readelf -h marble_vpn.so|grep 'Machine:.*AArch64'
readelf -d marble_vpn.so |grep -E 'NEEDED|BIND_NOW'
readelf --wide --dyn-syms /usr/sbin/connmand|awk '$7!="UND"&&$5=="GLOBAL"{print $8}'|sort -u >provide
readelf --wide --dyn-syms marble_vpn.so |awk '$7=="UND" && $5=="GLOBAL" && $8~/^(connman_|g_dbus_|__connman_|g_resolv_)/{print $8}'|sort -u >need
readelf --wide --dyn-syms marble_vpn.so |awk '$7!="UND"&&$5=="GLOBAL"{print "export="$8}'
awk 'NR==FNR {a[$1]=1;next} !($1 in a) {print "unresolved="$1;bad++}END{print "unresolved_count="bad+0;exit bad!=0}' provide need
echo "plugin_references=$(wc -l <need)"
