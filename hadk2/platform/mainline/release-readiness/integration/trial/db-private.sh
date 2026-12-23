#!/bin/sh
set -eu
umask 077
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
export MAKEFLAGS=-j1 OMP_NUM_THREADS=1 OMP_THREAD_LIMIT=1 RPM_BUILD_NCPUS=1 ZSTD_NBTHREADS=1
bb=/usr/libexec/marble-official/busybox
case "$1" in /run/mbl-rpm9.????????) ;; *) exit 8;;esac
[ "$(readlink /proc/self/ns/mnt)" != "$(readlink /proc/1/ns/mnt)" ] ||exit 9
[ "$(awk 'NR>2{print $1}' /proc/net/dev)" = lo: ]
grep -Eq '^Cpus_allowed_list:[[:space:]]+0$' /proc/self/status
mount --make-rprivate /
w=$1/ram
mount -t tmpfs -o mode=0700,size=768m,nodev,nosuid tmpfs "$w"
export TMPDIR="$w"
root=$w/private
pkg=$w/pkg
mkdir "$pkg"
cd "$pkg"
echo "scope=private|jobs=1|cpu=0|nice=19|net=lo|tmpfs=768|hooks=off"
cool(){
 sleep 1
 t=$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)
 a=$(awk '/^MemAvailable:/{print $2}' /proc/meminfo)
 k=$(df -Pk "$w"|awk 'END{print $3}')
 echo "budget=$1|temp=$t|available=$a|used=$k"
 [ "$t" -lt 355 ] && [ "$a" -gt 5000000 ] && [ "$k" -lt 725000 ]
 [ "$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)" = 4 ]
}
cool start
"$bb" timeout -k 2 178 tar -xf -
echo 'FILES_PIN  SHA256SUMS'|sha256sum -c -
"$bb" sha256sum -s -c SHA256SUMS
[ -z "$(find . -type l -print -quit)" ]
[ "$(find . -name '*.rpm'|wc -l)" = 60 ]
cool inputs
mkdir -p "$root/var/lib/rpm" "$root/etc"
printf 'root:x:0:0::/:/bin/false\nradio:x:1001:1001::/:/bin/false\n' > "$root/etc/passwd"
printf 'root:x:0:\nradio:x:1001:\n' > "$root/etc/group"
guard(){
 [ -n "$root" ] && [ "$root" = "$w/private" ] && [ "$root" = "$(readlink -f "$root")" ] &&
 [ "$PWD" = "$pkg" ] && [ "$(findmnt -rn -o TARGET --target "$root")" = "$w" ] &&
 [ "$(findmnt -rn -o FSTYPE --target "$root")" = tmpfs ] &&
 [ "$(readlink -f "$root/var/lib/rpm")" = "$root/var/lib/rpm" ] && [ ! -e "$root/proc/1" ] &&
 [ ! -e "$root/dev/sda" ] && [ ! -e "$root/run/systemd" ] ||exit 13
}
db(){
 guard
 case "$1" in
   -qa|-q) ;;
   -U|-e) set -- "$@" --noscripts --notriggers;;
   -V) set -- "$@" --noscripts;;
   *)exit 14;;
 esac
 "$bb" timeout -k 2 36 rpm --root "$root" --dbpath /var/lib/rpm "$@"
}
guard
"$bb" timeout -k 2 18 rpmdb --exportdb > "$w/live"
"$bb" timeout -k 2 18 rpmdb --root "$root" --dbpath /var/lib/rpm --importdb < "$w/live"
capture(){
 db -qa --qf '%{NAME}\t%{ARCH}\t%{EPOCHNUM}\t%{VERSION}\t%{RELEASE}\t%{SHA1HEADER}\n' > "$w/table"
 sort "$w/table" > "$w/$1.tsv"
 echo "point=$1|rows=$(wc -l < "$w/$1.tsv")|sha=$(sha256sum "$w/$1.tsv"|cut -d' ' -f1)"
 cmp "$1.tsv" "$w/$1.tsv"
}
capture live
remove=$(cat remove.names)
[ "$(wc -l < remove.names)" -eq 42 ]
db -e --test $remove
db -e --justdb $remove
capture stripped
cool baseline
db -U --test --replacepkgs seed/*.rpm old/*.rpm
db -U --replacepkgs seed/*.rpm old/*.rpm
capture baseline
[ ! -e "$root/usr/share/marble-init-policy" ]
[ "$(db -q --qf '%{SHA1HEADER}' jolla-developer-mode)" = 03ff1fb3998bf98e46982dd04455bbb69b8b8766 ]
echo 'seed=verified|app_header_included=0|developer=official|support=4|hybris=6'
snapshot(){
 guard
 (
 cd "$root"
 find . -path ./var/lib/rpm -prune -o \( -type l -o -type f \) -print > "$w/$1.list"
 sort "$w/$1.list" > "$w/files"
 "$bb" stat -c '%n|%u:%g:%a:%h' etc/passwd etc/group > "$w/$1.meta"
 while IFS= read -r f;do
   if [ -L "$f" ];then
      echo "link|$f|$(readlink "$f")"
   else
      sha256sum "$f" ||exit 37
   fi
 done < "$w/files" > "$w/$1.data"
 if grep -q '[[:space:]]' "$w/files";then exit 38;fi
 xargs "$bb" stat -c '%n|%u:%g:%a:%h' < "$w/files" >> "$w/$1.meta"
 [ "$(wc -l < "$w/files")" -gt 50 ]
 [ "$(wc -l < "$w/$1.meta")" -eq "$(($(wc -l < "$w/files")+2))" ]
 echo "payload=$1|entries=$(wc -l < "$w/files")|data=$(sha256sum "$w/$1.data"|cut -d' ' -f1)|meta=$(sha256sum "$w/$1.meta"|cut -d' ' -f1)"
 )
}
snapshot before
cool ready
db -U --test change/*.rpm
db -U change/*.rpm
capture trial
cool candidate
db -V $(cat verify.names) > "$w/verify" || { head -12 "$w/verify"; exit 21; }
[ ! -s "$w/verify" ]
[ "$(find "$root/lib/modules/7.2.8-marble-hadk2" -name '*.ko'|wc -l)" = 1393 ]
[ "$(wc -l < verify.names)" = 50 ]
(cd "$root";"$bb" sha256sum -s -c "$pkg/control.sha256")
echo 'verified=50|files=83|modules=1393|triggered=0'
/bin/sh "$pkg/stage.sh" "$root"
capture trial
cool rollback
erase=$(cat erase.names)
[ "$(wc -l < erase.names)" = 44 ]
db -e --test $erase
db -e $erase
db -U --test --oldpackage old/*.rpm
db -U --oldpackage old/*.rpm
capture baseline
db -V $(cat old.names) > "$w/lib.verify" ||{ head -8 "$w/lib.verify";exit 22; }
[ ! -s "$w/lib.verify" ]
[ ! -e "$root/usr/share/marble-init-policy" ] && [ ! -e "$root/usr/libexec/marble-policy-launch" ]
[ ! -e "$root/lib/modules/7.2.8-marble-hadk2" ]
snapshot after
cmp "$w/before.meta" "$w/after.meta"
cmp "$w/before.data" "$w/after.data"
echo "rollback=verified|restored_headers=753|hybris=6|init_policy=absent|hardware_reboot=0"
cool final
