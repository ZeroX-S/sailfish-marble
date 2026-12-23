#!/bin/sh
# Two immutable script inputs, whose content digests are pinned in 0.1-5.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
n=droid-config-halium-marble
[ "$(rpm -q "$n")" = "$n-0.1-5.noarch" ]
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
echo boot=$(cat /proc/sys/kernel/random/boot_id)
rpm -V --noscripts "$n" || echo config_delta=1
rpm -qR "$n"|sed 's/^/require|/'
rpm -q --provides "$n"|sed 's/^/provide|/'
[ -z "$(rpm -q --scripts "$n")" ]
for i in mount start;do
 f=/usr/bin/droid/marble-halium-$i.sh
 [ -f "$f" ] && [ ! -L "$f" ] && [ "$(stat -c %u "$f")" = 0 ]
 case "$i" in
 mount) h=9daec5742b3f4051a9e87103bd944d16c8fd581f1acbb46e50ae68a2ac239aa4;;
 start) h=3a844c9c659c9a9dd15460427cdbe1101e84531e0f995b733c8d2689e628dfd2;;
 esac
 echo "$h  $f"|sha256sum -c -
 printf 'static|%s|%s|' "$f" "$h"
 /usr/libexec/marble-official/busybox base64 "$f" | tr -d '\n'
 echo
done
echo rpmdb=$(rpm --eval '%{_dbpath}')
rpm --version
echo rootfs=$(stat -c '%d %i' /lib /usr/lib |tr '\n' '|')
echo radio_id=$(id -u radio) group=$(id -g radio)
echo availability_kib=$(df -Pk /run|awk 'END{print $4}')
echo end=$(cat /proc/sys/kernel/random/boot_id)
