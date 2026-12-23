#!/bin/sh
# Only bind a non-recursive private view; no blocks, no production unmounts.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
umask 077
[ "$(id -u):$(uname -r)" = 0:7.2.8 ] && grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
[ "$(lxc-info -n android -pH)" = 1445 ] && [ "$(awk '{print $22}' /proc/1445/stat)" = 1426 ]
r=/var/lib/marble-halium/partitions
[ -d "$r" ] && [ "$(realpath "$r")" = "$r" ] && [ "$(findmnt -nr -o FSTYPE --target /)" = ext4 ]
[ "$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)" = 4 ]
[ "$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)" -lt 350 ]
[ "$(findmnt -nr -o FSTYPE --mountpoint /run)" = tmpfs ]
for f in /marble-trial9 /marble-trial10 /run/mbl-estage.* /run/mbl-clean10.* /run/mbl-input10.*;do
 [ ! -e "$f" ] && [ ! -L "$f" ] ||exit 17
done
before(){
 echo "boot=$(cat /proc/sys/kernel/random/boot_id)|android=$(lxc-info -n android -pH)|tick=$(awk '{print $22}' /proc/1445/stat)"
 awk -v p="$r/" 'index($5,p)==1 {print "mount="$1"|source="$4"|target="substr($5,length(p)+1)"|type="$(NF-2)"|opts="$6}' /proc/self/mountinfo
 for k in "$r/vendor/etc/init/vndservicemanager.rc" /usr/share/halium-overlay/vendor/etc/init/vndservicemanager.rc /proc/1445/root/vendor/etc/init/vndservicemanager.rc;do
  [ -f "$k" ] && [ ! -L "$k" ] ||return 1
  echo "observed=$k|id=$(stat -Lc %d:%i "$k")|digest=$(sha256sum "$k"|cut -d' ' -f1)"
 done
}
state=$(before);echo "$state"
for f in / /run;do stat -f -c 'volume=%n|block=%S|free=%a|free_nodes=%d|type=%T' "$f";done
bb=/usr/libexec/marble-official/busybox
tmp=$(mktemp -d /run/mbl-input10.XXXXXXXX)
case "$tmp" in /run/mbl-input10.????????) ;;*)exit 19;;esac
trap 'rmdir "$tmp"' EXIT
echo "run=${tmp##*/}"
"$bb" timeout -k 2 145 ionice -c 3 taskset -c 0 nice -n 19 /usr/bin/unshare --net --mount --propagation private --fork --kill-child /bin/sh -es -- "$tmp" "$r" "$bb" <<'EOF'
set -eu
[ "$(readlink /proc/self/ns/mnt)" != "$(readlink /proc/1/ns/mnt)" ]
target=$1
source=$2
bb=$3
mount --make-rprivate /
[ "$(awk 'NR>2{print $1}' /proc/net/dev)" = lo: ]
[ "$(stat -c %u:%g:%a "$target")" = 0:0:700 ]
for name in odm system vendor;do
 src=$source/$name
 [ -d "$src" ] && [ ! -L "$src" ] && [ "$(findmnt -nr -o TARGET --target "$src")" = / ]
 mount --bind "$src" "$target"
 mount -o remount,bind,ro,nodev,nosuid,noexec "$target"
 [ "$(stat -Lc %d:%i "$target")" = "$(stat -Lc %d:%i "$src")" ]
 for flag in ro nodev noexec nosuid;do case ",$(findmnt -nr -o OPTIONS --mountpoint "$target")," in *",$flag,"*) ;; *)exit 20;;esac;done
 [ -z "$(awk -v s="$target/" 'index($5,s)==1{print $1}' /proc/self/mountinfo)" ] ||exit 21
 if [ "$name" = vendor ];then
  f=$target/etc/init/vndservicemanager.rc
  [ ! -L "$f" ] && [ -f "$f" ]
  echo "base_rc=$(sha256sum "$f"|cut -d' ' -f1)|id=$(stat -Lc %d:%i "$f")"
  sha256sum "$target"/lib64/hw/android.hardware.health@2.0-impl-2.1-qti.so|cut -d' ' -f1
 fi
 stats=$("$bb" du -skx "$target")
 objects=$("$bb" find "$target" -xdev |wc -l)
 overview=$("$bb" find "$target" -xdev -type f -exec "$bb" stat -c "%s %b %h %i" '{}' + |awk '{count++;if(!names[$4]++){n++;total+=$1;sectors+=$2};if ($3>1)multi++}END{print "files="count"|unique="n"|logical="total"|sectors="sectors"|multi_linked="multi+0}')
 links=$("$bb" find "$target" -xdev -type l |wc -l)
 special=$("$bb" find "$target" -xdev ! -type d ! -type l ! -type f|wc -l)
 echo "donor=$name|kib=$(echo "$stats"|awk '{print $1}')|entries=$objects|links=$links|special=$special|readonly=1|nested=0|$overview"
(
 cd "$target"
 [ "$(findmnt -rn -o FSTYPE --mountpoint .)" = ext4 ]
 [ "$special" = 0 ]
 case "$overview" in *"|multi_linked=0") ;;*)exit 26;;esac
 export TMPDIR=/run
 # Reconstruct the two offline manifest formats without returning the path lists.
 set -o pipefail
 count=$("$bb" find . -xdev |wc -l)
 [ "$count" = "$objects" ]
 manifest(){
   "$bb" find . -xdev -print0 |"$bb" xargs -0 -r -n 128 "$bb" stat -c '%f|%a|%u|%g|%N' |
   "$bb" awk -F'|' -v expected="$objects" '
   {if (NF!=5) exit 21
    kind=substr($1,1,1)
    if(kind=="a") t="l";else if(kind=="4") t="d";else if(kind=="8") t="f";else exit 22
    text=$5
    if(t=="l"){
      if(substr(text,1,1)!="\047"||substr(text,length(text),1)!="\047")exit 23
      text=substr(text,2,length(text)-2)
    }
    n=split(text,part,"\047 -> \047")
    if(n!=(t=="l"?2:1) || index(part[1],"\047") || index(part[2],"\047") || index(part[1],"\\\\"))exit 24
    print t"|"$2"|"$3"|"$4"|"part[1]"|"part[2]
   }END{if(NR!=expected)exit 25}'|"$bb" sort |"$bb" sha256sum |cut -d' ' -f1
 }
 meta=$(manifest)
 echo "meta=$name|sha=$meta|count=$objects"
 echo "mark=$name|begin=$(cut -d' ' -f1 /proc/uptime)"
 content=$("$bb" find . -xdev -type f -print0 |"$bb" sort -z |"$bb" xargs -0 -r -n 115 /bin/sh -ec '
  tool=/usr/libexec/marble-official/busybox
  [ "$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)" = 4 ]
  [ "$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)" -lt 350 ]
  "$tool" sha256sum "$@"
  "$tool" sleep .13
 ' files |"$bb" sha256sum |cut -d' ' -f1)
 echo "content=$name|sha=$content|end=$(cut -d' ' -f1 /proc/uptime)"
)
 umount "$target"
 [ ! -e "$target/etc" ]
 sleep .5
done
EOF
[ "$(before)" = "$state" ]
[ -z "$(ls -A "$tmp")" ] && [ "$(findmnt -nr -o TARGET --target "$tmp")" = /run ]
rmdir "$tmp";trap - EXIT
echo "screen=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)|failed=$(systemctl --failed --no-legend|wc -l)"
echo 'temporary=removed|live_mounts=unchanged|active_policy=absent'
