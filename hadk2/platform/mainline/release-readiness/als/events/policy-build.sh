#!/bin/sh
set -eu
cd /build
umask 022
ulimit -t 12
ulimit -v 180224
[ -z "$(ls -A /home)" ] && [ -z "$(ls -A /sys)" ] && [ ! -e /dev/sda ] && [ ! -e /run/dbus/system_bus_socket ]
[ "$(awk 'NR>2{print $1}' /proc/net/dev)" = lo: ]
[ "$(grep -Ec '^Cap(Eff|Bnd|Prm):[[:space:]]+0+$' /proc/self/status)" = 3 ]
grep -Eq 'Cpus_allowed_list:[[:space:]]+0$' /proc/self/status
echo 'scope=private|cpu=0|caps=0|net=lo'
gcc -fPIC -O1 -Werror -Wall -Wextra -shared -Wl,-z,now,-z,relro -fstack-protector-strong -I/usr/include/glib-2.0 -I/usr/lib64/glib-2.0/include light-policy.c -l:libglib-2.0.so.0 -o marble-light-check.so
