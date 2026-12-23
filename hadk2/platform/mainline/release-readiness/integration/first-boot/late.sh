#!/bin/sh
# Known compatibility aliases only. Never enumerate mounted media or user files.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
grep -Fxq ID=sailfishos /etc/sailfish-release
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
b=$(cat /proc/sys/kernel/random/boot_id)
echo "boot=$b|kernel=$(uname -r)"
bb=/usr/libexec/marble-official/busybox
for name in /media /media/sdcard /run/media /run/media/defaultuser /etc/oneshot.d/0/late/udisks2-symlink-mount-path;do
 if [ -L "$name" ];then
   case "$(readlink "$name")" in
     /run/media|../run/media|run/media) dest=run-media;;
     /run/media/defaultuser) dest=defaultuser;;
     /usr/lib/oneshot.d/udisks2-symlink-mount-path) dest=late-job;;
     *)dest=other;;
   esac
   echo "item=$name|kind=symlink|type=$dest"
 elif [ -d "$name" ];then stat -c 'item=%n|kind=dir|mode=%u:%g:%a' "$name"
 elif [ ! -e "$name" ];then echo "item=$name|kind=absent"
 else echo "item=$name|kind=other";fi
done
awk '$5=="/media" || $5=="/media/sdcard" || index($5,"/media/sdcard/")==1 {n++} END{print "mounts_under_old="n+0}' /proc/self/mountinfo
"$bb" timeout -k 1 3 loginctl list-sessions --no-legend --no-pager |awk '$4=="seat0"{n++;if($2==100000&&$3=="defaultuser")good++} END{print "seat0_count="n+0"|default_id_matches="good+0}'
"$bb" timeout -k 1 3 loginctl list-sessions |grep seat0 | tr -s " " |cut -d' ' -f4|awk '{n++;if($1=="defaultuser")good++;else if ($1=="seat0")seat++} END{print "legacy_parser_rows="n+0"|default_id_matches="good+0"|seat_token="seat+0}'
for p in /media /media/sdcard /usr/lib/oneshot.d/udisks2-symlink-mount-path /usr/bin/oneshot /usr/bin/groupadd-user /usr/lib/systemd/system/oneshot-root-late.service;do
 printf "file=%s|package=" "$p"
 rpm -qf --qf '%{NEVRA}\n' "$p" ||:
done
sha256sum /usr/lib/systemd/system/oneshot-root-late.service /usr/lib/oneshot.d/udisks2-symlink-mount-path /usr/bin/oneshot
for boot in 0 -1 -2;do
 "$bb" timeout -k 1 6 taskset -c 0 nice -n 19 journalctl -b "$boot" -u oneshot-root-late.service --no-pager -o cat|awk -v boot="$boot" '
 /rmdir/ && /\/media\/sdcard/ && /No such file or directory/ {missing++}
 /rmdir/ && /\/media\/sdcard/ && /Directory not empty/ {occupied++}
 /oneshot: \/etc\/oneshot.d\/0\/late\/udisks2-symlink-mount-path - FAIL$/ {failed++}
 /oneshot: \/etc\/oneshot.d\/0\/late\/udisks2-symlink-mount-path - OK$/ {ok++}
 END{print "late_boot="boot"|lines="NR"|missing="missing+0"|not_empty="occupied+0"|failed="failed+0"|ok="ok+0}'
done
echo "end=$(cat /proc/sys/kernel/random/boot_id)"
