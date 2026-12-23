#!/bin/sh
# Private mount namespace. Only three copies of known, pinned INI files change.
set -eu
umask 077
[ "$$" = 1 ]
case "$PWD" in /run/marble-device-map.????????) ;;*)exit 47;;esac
mount --make-rprivate /
export LC_ALL=C
bb=/usr/libexec/marble-official/busybox
dir=/usr/share/csd/settings.d
mkdir private
mount -t tmpfs -o size=1m,nosuid,nodev,noexec,mode=0700 tmpfs private
view=$PWD/private
cp "$dir"/*.ini "$view"
[ "$(ls -A "$view"|wc -l)" = 3 ]
(cd "$view";sha256sum -c ../settings.sha256)
mount --bind "$view" "$dir"
[ "$(findmnt -nro FSTYPE --mountpoint "$dir")" = tmpfs ]
[ "$(stat -c %d:%i "$dir")" = "$(stat -c %d:%i "$view")" ]
before=$(cat full)
keys=$(cat keymap)
get(){
 "$bb" timeout -k 1 2 ssu-sysinfo "$1"|sort|tr '\n' ','
}
[ "$before" = "$(get -f)" ] && [ "$keys" = "$(get -k)" ]
mkdir "$view/all"
for f in "$view"/*.ini;do mv "$f" "$view/all/";done
echo "empty=$(get -f)|keys=$(get -k)"
for f in "$view"/all/*.ini;do
 base=${f##*/}
 cp "$f" "$view/$base"
 echo "merge=$base|features=$(get -f)|keys=$(get -k)"
done
[ "$before" = "$(get -f)" ] && [ "$keys" = "$(get -k)" ]
count=0
for f in "$view"/all/*.ini;do
 base=${f##*/}
 for name in $(awk -F '=' '/^[A-Za-z0-9_]+=1$/ {print $1}' "$f");do
    sed "s/^$name=1$/$name=0/" "$f" > "$view/$base"
    echo "minus=$name|features=$(get -f)|keys=$(get -k)"
    cp "$f" "$view/$base"
    count=$((count+1))
 done
done
[ "$count" = 20 ]
for name in Reboot Suspend;do
 printf '[features]\n%s=0\n' "$name" > "$view/99-probe-hw-settings.ini"
 echo "fallback=$name|features=$(get -f)|keys=$(get -k)"
done
mv "$view/99-probe-hw-settings.ini" "$view/unused"
[ "$before" = "$(get -f)" ] && [ "$keys" = "$(get -k)" ]
(cd "$dir";sha256sum -c "$OLDPWD/settings.sha256")
echo 'view_replay=pass|edited_production=0|explicit=20|fallback=2'
