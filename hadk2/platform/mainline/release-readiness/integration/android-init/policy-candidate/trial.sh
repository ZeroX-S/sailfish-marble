#!/bin/sh
# Caller uses the pinned upload-probe.py transport. The only host object
# created by this test is an empty mountpoint in that run's temporary folder.
set -eu
umask 077
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
boot=$(cat /proc/sys/kernel/random/boot_id)
[ "$boot" = 717ffe79-92d6-44ea-80ed-e52a7fd3abc7 ] && [ "$(uname -r)" = 7.2.8 ] ||exit 11
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
[ "$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)" = 4 ] && [ "$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)" -lt 350 ] || exit 12
[ "$(awk '/^MemAvailable:/{print $2}' /proc/meminfo)" -gt 2600000 ]
[ "$(findmnt -nr -o FSTYPE --mountpoint /run)" = tmpfs ]
case "$PROBE" in /run/marble-wave11e-probe.????????/probe) ;; *) exit 13;; esac
[ "$(readlink -f "$PROBE")" = "$PROBE" ] && [ "$(stat -c %u:%h:%s "$PROBE")" = 0:1:12847 ] ||exit 14
bb=/usr/libexec/marble-official/busybox
pin=f7fc67d1004d64c04aa2f15512d828d7156bada08bb7723e1450b99b7bf98eac
expected='adaptation-marble-init-policy-candidate-0.1-1.hadk2.1.aarch64|e5f64edb1e22d733c83da86a61b1af82aeac598a'
host=3ce93aee0b7116a56d90a830982937a2e79becea27d8f8797d9ad9524dc2e50e
prefix=/usr/share/marble-init-policy-candidate
qf='%{NEVRA}|%{SHA1HEADER}\n'
echo "$pin  $PROBE"|sha256sum -c -
rpm -K --nosignature "$PROBE"
[ "$(rpm -qp --qf "$qf" "$PROBE")" = "$expected" ]
for field in scripts triggers filetriggers;do
 content=$(rpm -qp --"$field" "$PROBE")
 [ -z "$content" ]
done
rpm -qpl "$PROBE" |awk -v p="$prefix" '$0!=p && index($0,p"/")!=1{bad++} END{exit(bad||NR!=18)}'
report(){
 [ "$(lxc-info -n android -pH)" = 1445 ] && [ "$(pidof connmand)" = 5874 ] && [ "$(pidof lipstick)" = 14607 ] ||return 11
 [ "$(rpm -q adaptation-marble-native-aw88263s)" = adaptation-marble-native-aw88263s-0.1-11.aarch64 ] ||return 12
 for path in "$prefix" /run/marble-policy-rpm.* /run/marble-halium/hardware-policy /run/marble-halium/init-policy;do
  [ ! -e "$path" ] && [ ! -L "$path" ] ||return 13
 done
 echo "boot=$(cat /proc/sys/kernel/random/boot_id)|digest=$("$bb" timeout -k 1 10 taskset -c 0 nice -n 19 rpm -qa --qf "$qf"|sort|sha256sum|cut -c1-64)"
 for p in 1445 1417 5874 14607 14539 335 28900;do awk '{print "process="$1"|start="$22}' /proc/"$p"/stat ||return 14;done
 for n in droid-hal-init connman mce sensorfwd;do
  systemctl show "$n.service" -p NRestarts -p ActiveState -p MainPID|tr '\n' '|';echo
 done
 sha256sum /run/marble-halium/android.conf
}
before=$(report)
echo "$before"|grep -Fxq "boot=$boot|digest=$host"
echo "$before"
echo "artifact=$pin|package=$expected|system_actions=0"
dir=$(mktemp -d "$(dirname "$PROBE")/isolated.XXXXXXXX")
trap 'rmdir "$dir"' EXIT
mnt=$(readlink /proc/self/ns/mnt)
for mode in interruption normal;do
 [ -z "$(ls -A "$dir")" ] && [ "$(readlink /proc/self/ns/mnt)" = "$mnt" ] || exit 31
 rc=0
 "$bb" timeout -k 2 37 taskset -c 0 nice -n 19 unshare --mount --net --uts --ipc --fork --kill-child --propagation private /bin/sh -s -- "$dir" "$mnt" "$host" "$expected" "$qf" "$mode" "$prefix" <<'CHILD' ||rc=$?
set -eu
dir=$1; prior=$2; host=$3; expected=$4; qf=$5; mode=$6; prefix=$7
[ "$(readlink /proc/self/ns/mnt)" != "$prior" ]
[ "$(awk 'NR>2{print $1}' /proc/net/dev)" = lo: ]
[ "$(awk '/^Cpus_allowed_list:/{print $2}' /proc/self/status)" = 0 ]
mount --make-rprivate /
mount -t tmpfs -o mode=0700,size=144m,nosuid,nodev,noexec tmpfs "$dir"
cd "$dir"
[ "$(findmnt -nr -o FSTYPE --mountpoint "$dir")" = tmpfs ]
root=$dir/root
mkdir -p root/var/lib/rpm root/etc originals edited defs
printf 'root:x:0:0::/:/bin/sh\n' >root/etc/passwd
printf 'root:x:0:\n' >root/etc/group
db(){
 [ "$root" = "$dir/root" ] && [ "$(readlink -f "$root")" = "$root" ] && [ ! -e "$root/proc" ] || return 20
 /usr/libexec/marble-official/busybox timeout -k 1 12 rpm --root "$root" --dbpath /var/lib/rpm "$@"
}
rpmdb --exportdb >headers
rpmdb --root "$root" --dbpath /var/lib/rpm --importdb <headers
db -qa --qf "$qf"|sort >before
[ "$(wc -l <before)" = 800 ] && [ "$(sha256sum before|cut -c1-64)" = "$host" ] ||exit 21
pkg=adaptation-marble-init-policy-candidate
db -i --test --notriggers "$PROBE"
db -i --notriggers "$PROBE"
db -V --noscripts "$pkg"
db -qa --qf "$qf"|sort >added
[ "$(wc -l <added)" = 801 ] && [ "$(db -q --qf "$qf" "$pkg")" = "$expected" ] ||exit 22
grep -Fxv "$expected" added|cmp - before
source=$root$prefix
(cd "$source";sha256sum -c SHA256SUMS >/dev/null;sha256sum -c after.sha256 >/dev/null)
[ "$(wc -l <"$source/policy.conf")" = 7 ]
(cd /run/marble-halium/root;sha256sum -c "$source/before.sha256" >/dev/null)
cp /run/marble-halium/android.conf scope.conf
count=0
while read -r key eq from to other;do
 [ "$key:$eq:$from:$other" = "lxc.mount.entry:=:/run/marble-halium/init-policy/$to:none bind,ro 0 0" ] ||exit 24
 case "$to" in *..*|/*)exit 25;;system/bin/on-post-data.sh|vendor/etc/init/*.rc) ;;*)exit 26;;esac
 [ -f "$source/$to" ] && [ ! -L "$source/$to" ] ||exit 27
 mkdir -p "originals/$(dirname "$to")" "edited/$(dirname "$to")"
 cp -p "/run/marble-halium/root/$to" "originals/$to"
 cp "$source/$to" "edited/$to"
 if [ "$to" = system/bin/on-post-data.sh ];then
    chmod 755 "edited/$to";chown 0:2000 "edited/$to";sh -n "edited/$to"
 else chmod 644 "edited/$to";fi
 [ "$(stat -c %u:%g:%a "edited/$to")" = "$(stat -c %u:%g:%a "originals/$to")" ]
 printf 'lxc.mount.entry = %s/edited/%s %s none bind,ro 0 0\n' "$dir" "$to" "$to" >>scope.conf
 mount --bind "$dir/edited/$to" "$dir/originals/$to"
 mount -o remount,bind,ro,nosuid,nodev,noexec "$dir/originals/$to"
 [ "$(stat -c %d:%i "originals/$to")" = "$(stat -c %d:%i "edited/$to")" ]
 awk -v dst="$dir/originals/$to" '$5==dst && $6~/^ro,/ && $6~/noexec/{n++} END{exit n!=1}' /proc/self/mountinfo
 count=$((count+1))
done <"$source/policy.conf"
[ "$count" = 7 ]
(cd originals;sha256sum -c "$source/after.sha256" >/dev/null)
[ "$(lxc-info -n marble-policy-preview -P "$dir/defs" --rcfile="$dir/scope.conf" -sH)" = STOPPED ]
echo "verified=$mode|old=800|installed=801|unrelated=800|files=12|binds=7|parser=STOPPED|executions=0"
if [ "$mode" = interruption ];then exit 73;fi
while read -r key eq from to other;do umount "$dir/originals/$to";done <"$source/policy.conf"
(cd originals;sha256sum -c "$source/before.sha256" >/dev/null)
db -e --test --notriggers "$pkg"
db -e --notriggers "$pkg"
db -qa --qf "$qf"|sort|cmp - before
[ ! -e "$source" ] && [ ! -L "$source" ] ||exit 28
echo "rollback=800|unbound=7|files=absent|sha=$host"
CHILD
 [ "$mnt" = "$(readlink /proc/self/ns/mnt)" ] && [ -z "$(ls -A "$dir")" ] ||exit 35
 awk -v d="$dir" '$5==d || index($5,d"/")==1 {bad++} END{exit bad!=0}' /proc/self/mountinfo
 case "$mode:$rc" in interruption:73|normal:0) ;;*)echo "unexpected=$mode|rc=$rc";exit 36;;esac
 [ "$before" = "$(report)" ] ||exit 37
 echo "released=$mode|child=$rc|mounts=0|files=0|original=equal"
done
rmdir "$dir"
trap - EXIT
report
echo "end=$(cat /proc/sys/kernel/random/boot_id)|private=removed"
