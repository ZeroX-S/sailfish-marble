#!/bin/sh
# Select real host-side inputs, without dereferencing guest absolute links.
set -eu
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
echo "boot=$(cat /proc/sys/kernel/random/boot_id)|lxc=$(lxc-info -n android -pH)"
bb=/usr/libexec/marble-official/busybox
"$bb" --list|grep -Ex 'sh|awk|chown|chmod|sha256sum|cmp|readlink|wc|mkdir|stat|rm|mv|cp|find|sort|cat|test|id|ls|cut|ln|grep|sha1sum|sed|xargs|mktemp'|tr '\n' ' ';echo
cd /run/marble-halium/root
[ "$(readlink system_ext)" = /system/system_ext ]
for f in system system/etc system/etc/init system/etc/init/hw vendor vendor/etc vendor/etc/init system/bin system/system_ext system/system_ext/etc system/system_ext/etc/init;do
 [ -d "$f" ] && [ ! -L "$f" ] ||exit 11
done
for f in odm product vendor/odm system/product;do
 if [ -e "$f" ] || [ -L "$f" ];then stat -c 'auxiliary=%n|%F|%u:%g:%a' "$f";readlink "$f"||:;fi
done
set -- init.environ.rc system/bin/on-post-data.sh system/etc/init/hw/*.rc system/etc/init/*.rc system/system_ext/etc/init/*.rc vendor/etc/init/*.rc
[ "$#" = 217 ]
for f in "$@";do
 [ -f "$f" ] && [ ! -L "$f" ] || { echo "special=$f";exit 12; }
done
echo "snapshot=$#"
taskset -c 0 nice -n 19 sha256sum "$@"
taskset -c 0 nice -n 19 stat -c 'src=%n|%u:%g:%a:%s' "$@"
echo "end=$(cat /proc/sys/kernel/random/boot_id)|lxc=$(lxc-info -n android -pH)"
