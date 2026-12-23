#!/bin/sh
export COPYFILE_DISABLE=1
# Run inside the isolated ARM64 tool view. One source at a time.
set -eu
umask 077
cd /build
ulimit -t 22
ulimit -v 205000
ulimit -c 0
export SOURCE_DATE_EPOCH=1797552000 MAKEFLAGS=-j1 OMP_NUM_THREADS=1 OMP_THREAD_LIMIT=1
[ -z "$(ls -A /home)" ] && [ -z "$(ls -A /sys)" ] && [ ! -e /dev/sda ] && [ ! -e /run/dbus/system_bus_socket ]
[ "$(awk 'NR>2{print $1}' /proc/net/dev)" = lo: ]
[ "$(grep -Ec '^Cap(Eff|Bnd|Prm):[[:space:]]+0+$' /proc/self/status)" = 3 ]
grep -Eq 'Cpus_allowed_list:[[:space:]]+0$' /proc/self/status
echo "isolation=tmpfs|jobs=1|cpu=0|delay=1|caps=0|memory_kib=$(ulimit -v)|network=lo"
echo '3af5783f66b7e734fa6d994ba6dc3de7d0d9a3228cb0ef673da2f7bc7f13146d  /usr/sbin/connmand'|sha256sum -c -
[ "$(gcc -dumpmachine)" = aarch64-meego-linux-gnu ]
gcc -dumpfullversion
incs="-I. -Iinclude -Igdbus -Isrc -I/usr/include/libnl3 -I/usr/include/gsupplicant -I/usr/include/dbusaccess -I/usr/include/dbuslogserver -I/usr/include/dbuslogserver/dbus -I/usr/include/gofono -I/usr/include/gofonoext -I/usr/include/gutil -I/usr/include/libmce-glib -I/usr/include/glib-2.0 -I/usr/lib64/glib-2.0/include -I/usr/include/dbus-1.0 -I/usr/lib64/dbus-1.0/include"
compile(){
 sleep 1
 echo "compile=$1"
 gcc -std=gnu11 -g0 -Os -fPIE -fstack-protector-strong -D_FORTIFY_SOURCE=2 -Wall    -Werror=implicit-function-declaration -Werror=incompatible-pointer-types -Werror=return-type    -D_GNU_SOURCE -DHAVE_CONFIG_H -DSYSTEMD -DGLOBALPROXY_PLUGIN    -DCONNMAN_PLUGIN_BUILTIN -DSYSTEMD_RESOLVED_DNS_BACKEND -DDNS_BACKEND_V4='"127.0.0.53"'    -DSTATEDIR='"/run/connman"' -DPLUGINDIR='"/usr/lib64/connman/plugins"' -DSCRIPTDIR='"/usr/lib64/connman/scripts"'    -DDEFAULT_STORAGE_ROOT='"/var/lib"' -DDEFAULT_USER_STORAGE='".config"' -DRUNSTATEDIR='"/run"'    -DCONFIGDIR='"/etc/connman"' -DDEFAULT_VPN_STATEDIR='"/run/connman-vpn"'    $incs -c "$1" -o "$2"
}
[ "$(wc -l <units)" -le 29 ] && [ ! -e output ]
mkdir output
while read -r unit;do
 obj=$(echo "${unit%.c}"|tr / _)
 compile "$unit" "output/$obj.o"
done <units
n=$(wc -l <units)
test "$(ls output/*.o | wc -l)" = "$n"
sleep 1
tar --exclude='._*' --exclude='.DS_Store' -czf objects.tgz -C output .
echo "group_done=$n|bytes=$(wc -c <objects.tgz)"
