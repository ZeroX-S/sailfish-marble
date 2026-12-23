#!/bin/sh
set -eu
umask 077
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
export MAKEFLAGS=-j1 OMP_NUM_THREADS=1 OMP_THREAD_LIMIT=1 RPM_BUILD_NCPUS=1 ZSTD_NBTHREADS=1
base=$PWD
case "$base" in /run/mbl-image9.????????) ;;*)exit 30;;esac
[ "$$" = 1 ] && [ "$base" = "$(readlink -f "$base")" ] && [ "$1" = /run/CACHE_ID ]
[ "$(readlink /proc/1/ns/mnt)" != "$(readlink /proc/self/ns/mnt)" ]
[ "$(awk 'NR>2{print $1}' /proc/net/dev)" = lo: ]
[ "$(awk '/^Cpus_allowed_list:/{print $2}' /proc/self/status)" = 0 ]
[ "$(readlink /proc/1/ns/pid)" != "$(readlink /proc/self/ns/pid)" ]
mount --make-rprivate /
mount -t proc -o nosuid,nodev,noexec,ro proc /proc
[ "$(readlink /proc/1/ns/pid)" = "$(readlink /proc/self/ns/pid)" ]
[ "$(readlink /proc/1/ns/mnt)" = "$(readlink /proc/self/ns/mnt)" ]
hostname marble-build
w=$base/isolated
mode=$2
case "$mode" in verify|install|combined) ;;*)exit 31;;esac
mount -t tmpfs -o size=2480m,nosuid,nodev,mode=0700,nr_inodes=190000 tmpfs "$w"
bb=$base/busybox
chmod 700 "$bb"
tool=$w/tool
r=$tool/target
o=$w/records
inputs=$w/inputs
mkdir -m700 "$o" "$inputs" "$tool"
mount --bind "$1" "$inputs"
mount -o remount,bind,ro,nosuid,nodev,noexec "$inputs"
( cd "$inputs"; "$bb" sha256sum -s -c inputs.sha256 && "$bb" sha256sum -s -c SHA256SUMS )
echo 'inputs=795|hashes=verified|scope=private|scratch_mib=2480|jobs=1|cpu=0|nice=19|network=lo'
cooldown(){
 sleep 2
 count=0
 while :;do
   a=$(awk '/^MemAvailable:/{print $2}' /proc/meminfo)
   t=$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)
   used=$(df -Pk "$w"|awk 'END{print $3}')
   echo "budget=$1|available_kib=$a|temp_dc=$t|ram_kib=$used"
   [ "$a" -gt 4900000 ] && [ "$used" -lt 2380000 ] && [ "$t" -lt 355 ] ||exit 32
   [ "$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)" = 4 ] ||exit 33
   [ "$t" -lt 335 ] && break
   count=$((count+1));[ "$count" -le 5 ] ||exit 34
   sleep 6
 done
}
cooldown admitted
# The parent performs mounts. RPM and its scriptlets cannot mount, load
# modules, alter the clock, reboot, ptrace or manage the host network.
limited(){
 env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C TZ=UTC HOME=/root SYSTEMD_OFFLINE=1 MIC_RUN=1 \
     OMP_NUM_THREADS=1 OMP_THREAD_LIMIT=1 RPM_BUILD_NCPUS=1 ZSTD_NBTHREADS=1 \
     /usr/sbin/capsh --drop=DROP_CAPS --no-new-privs --shell=/bin/sh -- -c 'exec /usr/sbin/chroot "$@"' assemble "$@"
}
safe_dir(){
 [ -d "$1" ] && [ ! -L "$1" ] && [ "$(readlink -f "$1")" = "$1" ] ||exit 35
}
devices(){
 d=$1
 for sub in dev run proc sys;do
  [ ! -L "$d/$sub" ] ||exit 36
  if [ ! -d "$d/$sub" ];then mkdir -m755 "$d/$sub";fi
  safe_dir "$d/$sub"
  if [ "$sub" = run ] && [ "$d" = "$tool" ];then
    [ "$(ls -1A "$d/$sub")" = "$(printf '%s\n' motd motd.d setrans)" ] ||{ ls -1A "$d/$sub";exit 37; }
    [ -d "$d/run/setrans" ] && [ -d "$d/run/motd.d" ] && [ -f "$d/run/motd" ]
  else
    [ -z "$(ls -A "$d/$sub")" ] ||{ echo "occupied=$sub";exit 37; }
  fi
 done
 mount -t tmpfs -o mode=0755,size=1m,nosuid,noexec,nodev tmpfs "$d/dev"
 mount -t tmpfs -o mode=0755,size=24m,nosuid,nodev tmpfs "$d/run"
 mount -t tmpfs -o mode=0755,size=1m,nosuid,noexec,nodev,ro tmpfs "$d/sys"
 mount -t proc -o ro,subset=pid,nosuid,nodev,noexec proc "$d/proc"
 for node in null zero random urandom;do
   [ -c "/dev/$node" ] && [ ! -L "/dev/$node" ] ||exit 38
   touch "$d/dev/$node";mount --bind "/dev/$node" "$d/dev/$node"
 done
 [ ! -e "$d/proc/sys" ] && [ ! -e "$d/dev/block" ] && [ ! -e "$d/run/dbus" ] && [ ! -e "$d/dev/snd" ]
}
# Construct a package manager from 29 pinned RPMs. Extraction occurs inside
# an initially empty chroot and no original root is imported.
cp "$bb" "$tool/busybox"
chmod 700 "$tool/busybox"
limited "$tool" /busybox true
n=0
while read -r path;do
 case "$path" in data/*.rpm) ;;*)exit 39;;esac
 echo "tool_rpm=$n"
 rpm2cpio "$inputs/$path" > "$w/unpack"
 limited "$tool" /busybox cpio -idmu < "$w/unpack"
 rm "$w/unpack"
 n=$((n+1))
done < "$base/bootstrap.lst"
[ "$n" = 29 ] && [ -z "$(find "$tool" \( -type c -o -type b -o -type s \) -print -quit)" ]
mkdir -m755 "$r" "$tool/packages"
mount --bind "$inputs/data" "$tool/packages"
mount -o remount,bind,ro,nosuid,nodev,noexec "$tool/packages"
devices "$tool"
devices "$r"
limited "$tool" /busybox sh -ec '
 [ ! -e /dev/input ] && [ ! -e /dev/socket ] && [ ! -e /target/dev/block ] && [ ! -e /proc/sys ]
 [ -z "$(/busybox ls -A /sys)" ] && [ ! -e /home/defaultuser ]
 [ ! -e /target/run/systemd ] && [ ! -e /run/dbus ] && [ ! -e /target/var/lib/rpm ]
 /busybox grep -E "^(CapEff|CapBnd|NoNewPrivs|Cpus_allowed_list):" /proc/self/status
 /busybox grep -Eq "^NoNewPrivs:[[:space:]]+1$" /proc/self/status
 /busybox grep -Eq "^CapBnd:[[:space:]]+EXPECTED_MASK$" /proc/self/status
 [ "$(/usr/bin/rpm --eval "%{_db_backend}")" = ndb ]
 /usr/bin/rpm --version
 command -v xargs;command -v groupadd
'
echo 'bootstrap=29|data_nodes=4|system_bus=absent|host_home=absent|rpmdb_absent=1'
safe_dir "$r"
umask 022
db(){ limited "$tool" /usr/bin/rpm --root /target --dbpath /var/lib/rpm "$@"; }
run(){ limited "$r" "$@"; }
qf='%{NAME}\t%{ARCH}\t%{EPOCHNUM}\t%{VERSION}\t%{RELEASE}\t%{SHA1HEADER}\n'
snapshot(){
 db -qa --qf "$qf" >"$o/rows"
 sort "$o/rows" > "$o/$1.tsv"
 echo "state=$1|count=$(wc -l < "$o/$1.tsv")|hash=$(sha256sum "$o/$1.tsv"|cut -d' ' -f1)"
 if [ "$1" = installed ];then
   grep -v '^gpg-pubkey[[:space:]]' "$o/$1.tsv" >"$o/filtered"
   cmp "$inputs/expected.tsv" "$o/filtered"
   grep '^gpg-pubkey[[:space:]]' "$o/$1.tsv" > "$o/public"
   cmp "$base/public.tsv" "$o/public"
 else
   cmp "$base/$1.tsv" "$o/$1.tsv"
 fi
}
db --initdb
snapshot start
[ ! -s "$o/start.tsv" ]
cooldown bootstrap
transaction(){
 phase=$1
 set -- $(cat "$base/$phase.lst")
 [ "$#" -gt 0 ]
 echo "phase=$phase|packages=$#"
 if ! db -U --test "$@" > "$o/$phase.test" 2>&1;then tail -20 "$o/$phase.test";exit 40;fi
 if [ "$phase" = preflight ];then echo "complete_dependencies=$#";return;fi
 if ! db -U "$@" > "$o/$phase.log" 2>&1;then tail -35 "$o/$phase.log";exit 41;fi
 echo "offline_bus_errors=$phase|count=$(grep -Fxc 'error: Cannot autolaunch D-Bus without X11 $DISPLAY' "$o/$phase.log" ||:)"
 if grep -Ei 'scriptlet failed|scriptlet failure|error:|segmentation fault|Failed to execute' "$o/$phase.log" |grep -Fvx 'error: Cannot autolaunch D-Bus without X11 $DISPLAY';then exit 42;fi
 printf 'scriptlets=%s|sha=%s|rows=%s|deferred=%s|ignored_systemctl=%s|bus_missing=%s|missing_key=%s\n' "$phase" \
  "$(sha256sum "$o/$phase.log"|cut -d' ' -f1)" "$(wc -l < "$o/$phase.log")" \
  "$(grep -c 'job saved OK' "$o/$phase.log" || :)" "$(grep -c 'Running in chroot, ignoring request' "$o/$phase.log" || :)" \
  "$(grep -c 'Failed to create bus connection' "$o/$phase.log" || :)" "$(grep -c '47394f23: NOKEY' "$o/$phase.log" || :)"
 snapshot "$phase"
 cooldown "$phase"
}
transaction preflight
[ "$mode" != verify ] ||exit 0
transaction early
[ ! -e "$r/etc/machine-id" ] && [ ! -L "$r/etc/machine-id" ]
touch "$r/etc/machine-id"
tr -d '-' < /proc/sys/kernel/random/uuid > "$r/run/assembly-id"
mount --bind "$r/run/assembly-id" "$r/etc/machine-id"
transaction manager
run /bin/sh -ec 'test -x /usr/bin/xargs && test -x /usr/bin/add-oneshot;grep -Fxq ID=sailfishos /etc/sailfish-release;grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release'
run /bin/sh -s < "$base/radio.sh"
transaction core
run /bin/sh -ec 'test "$(stat -c %u:%g /var/lib/ofono)" = 1001:1001'
run /bin/sh -eu -s < "$base/accounts.sh"
for f in passwd group;do
 p="$r/etc/$f"
 [ -f "$p" ] && [ ! -L "$p" ] && [ "$(readlink -f "$p")" = "$p" ]
 awk -F: '$1=="system" || $3==1000 {exit 1}' "$p"
 cp "$p" "$r/run/$f"
 case "$f" in
  passwd) echo 'system:x:1000:1000:Fingerprint HAL:/:/sbin/nologin';;
  group) echo 'system:x:1000:';;
 esac >> "$r/run/$f"
 mount --bind "$r/run/$f" "$p"
 mount -o remount,bind,ro "$p"
done
transaction extras
run /bin/sh -eu -c '
 [ "$(id -u system):$(id -g system)" = 1000:1000 ]
 [ "$(stat -c %u:%g:%a /var/lib/sailfish-fpd)" = 0:1000:770 ]
 [ "$(stat -c %u:%g:%a /var/lib/sailfish-fpd/templates)" = 1000:1000:700 ]
 [ -z "$(ls -A /var/lib/sailfish-fpd/templates)" ]'
for f in passwd group;do umount "$r/etc/$f";done
if run /usr/bin/getent passwd system >/dev/null;then exit 43;fi
echo 'radio=1001|nfc=990|wifi=1010|temporary_fp_identity=removed'
v=/var/lib/marble-halium/partitions/vendor/firmware/vpu20_4v.mbn
[ "$(readlink -f "$v")" = "$v" ] && [ -f "$v" ]
echo "62660bdf0112255b9f180c9d8479205444206a2899fdb2a1b21b8772e5707365  $v" |sha256sum -c -
run /bin/sh -ec 'mkdir -p /var/lib/marble-halium/partitions/vendor/firmware'
safe_dir "$r${v%/*}"
[ ! -e "$r$v" ] && [ ! -L "$r$v" ]
cp "$v" "$r$v"
chmod 644 "$r$v"
transaction installed
sed 's/warning: Unable to reset nice value: Permission denied//g' "$o/installed.log" | grep -E '^(.*[/].*:[[:space:]]OK|[a-z_]+=)' |head -50
echo "nice_reset_denied=$(grep -ho 'Unable to reset nice value: Permission denied' "$o"/*.log |wc -l)"
echo "complete_install=797|base_headers_imported=0|triggers=enabled|target_rpm_count=$(run /usr/bin/rpm -qa |wc -l)"
umount "$r/etc/machine-id"
[ ! -s "$r/etc/machine-id" ] && [ ! -L "$r/etc/machine-id" ]
rc=0;run /usr/bin/rpm -Va --noscripts > "$o/all.verify" 2>&1 ||rc=$?
echo "verify=$rc|rows=$(wc -l < "$o/all.verify")|hash=$(sha256sum "$o/all.verify"|cut -d' ' -f1)"
head -70 "$o/all.verify"
echo 'end_verify=1'
cooldown verified
if [ "$mode" = combined ];then . "$base/combined.sh";fi
echo 'empty_install=finished|user_data=absent|target_systemd=not_running'
