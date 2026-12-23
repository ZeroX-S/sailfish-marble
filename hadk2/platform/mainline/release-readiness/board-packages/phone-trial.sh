#!/bin/sh
# Run using the pinned, bounded USB transport. All mutable RPM operations
# below require one of two private RPM roots under this run's tmpfs directory.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
umask 077
bb=/usr/libexec/marble-official/busybox
hyb_old=;hyb_new=;hyb_names=;rpm_count=82
case "$(sha256sum "$PROBE"|cut -d' ' -f1)" in
 7062fd61d911a9cb785ab365e06f61fecfeec95f35efcf350322e5cba91e1287) abi=hadk1;;
 c88f388ee13de7c71e7ef35c10f5afd53d0c5ce909b3355a9c3bdcb4336a0270) abi=hadk2;;
 183f1d739d46a4079b447377eb3cf6f55da0c144709c7081224ac866967aef3b|e73fea4965c7642ebd4d821c9fb713e9c58c7123909bd90c517050b01f624bb3)
   abi=hadk2;hyb_old='hybris/old/*.rpm';hyb_new='hybris/new/*.rpm';rpm_count=94;;
 *) exit 10;;
esac
v=7.2.8-marble-$abi
kernel=kernel-adaptation-halium-marble-$abi
echo "target_abi=$v"
conf=droid-config-halium-marble
boot=$(cat /proc/sys/kernel/random/boot_id)
[ "$(uname -r)" = 7.2.8 ] && [ "$(id -u)" = 0 ] || exit 2
tr '\000' '\n' </proc/device-tree/compatible | grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
grep -Fxq ID=sailfishos /etc/sailfish-release
[ "$(findmnt -rn -o FSTYPE --target /run)" = tmpfs ]
[ "$(df -Pk /run|awk 'END{print $4}')" -gt 2400000 ]
[ "$(awk '/^MemAvailable:/{print $2}' /proc/meminfo)" -gt 4200000 ]
[ "$(rpm -q "$conf")" = "$conf-0.1-5.noarch" ]
[ "$(rpm -q adaptation-marble-native-aw88263s)" = adaptation-marble-native-aw88263s-0.1-11.aarch64 ]
[ "$(stat -c %u:%g:%a /var/lib/ofono/provisioning)" = 1001:1001:600 ]
w=$(mktemp -d /run/marble-board.XXXXXXXX)
echo "run=${w##*/}|boot=$boot|kernel=$(uname -r)"
qf='%{NEVRA}|%{SHA1HEADER}\n'
live_db(){
 "$bb" timeout -k 2 12 rpm -qa --qf "$qf" > "$w/current"
 sort "$w/current"
}
live_state(){
 cat /proc/sys/kernel/random/boot_id /sys/module/snd_soc_aw88261/version
 for p in lipstick pulseaudio sensorfwd dsme-server mce;do pidof "$p" || return 1;done
 systemctl show marble-halium-camera.service -p MainPID -p NRestarts
}
finish(){
 res=$?
 trap - EXIT HUP INT TERM
 cd /
 if [ -s "$w/initial.headers" ]; then
  live_db > "$w/end.headers" && cmp "$w/initial.headers" "$w/end.headers" || res=81
 fi
 if [ -n "${initial:-}" ];then [ "$(live_state)" = "$initial" ] || res=82;fi
 [ "$(cat /proc/sys/kernel/random/boot_id)" = "$boot" ] || res=83
 [ ! -e "/lib/modules/$v" ] && [ ! -L "/usr/lib/modules/$v" ] || res=84
 rm -rf -- "$w" || res=85
 [ ! -e "$w" ] || res=86
 echo "cleanup=$res"
 [ "$res" -ne 0 ] || echo "sailfish_test=ready|run=${w##*/}|scope=tmpfs-board-rpm|production_modified=0|boot_changed=0"
 exit "$res"
}
trap finish EXIT
trap 'exit 2' HUP INT TERM
initial=$(live_state)
live_db > "$w/initial.headers"
[ "$(wc -l < "$w/initial.headers")" -eq 795 ]
[ ! -e "/lib/modules/$v" ] && [ ! -L "/usr/lib/modules/$v" ] || exit 3
mkdir "$w/pkgs"
cd "$w/pkgs"
tar -xf "$PROBE"
"$bb" sha256sum -s -c SHA256SUMS
"$bb" sha256sum -s -c static.sha256
while read -r mode path;do [ "$(stat -c %u:%g:%a "$path")" = "0:0:$mode" ] || exit 11;done < modes
while read -r path;do [ ! -e "$path" ] && [ ! -L "$path" ] || exit 12;done < absent
rpm -qa --qf '%{NAME} %{SHA1HEADER}\n'|grep '^adaptation-marble-' |sort > "$w/seen"
cmp old-headers "$w/seen"
if [ "$rpm_count" = 94 ];then
 hyb_names=$(cut -d' ' -f1 hybris/old-headers)
 rpm -qa --qf '%{NAME} %{SHA1HEADER}\n'|grep '^libhybris'|sort > "$w/hyb"
 cmp hybris/old-headers "$w/hyb"
 rpm -qp --qf '%{NEVRA}\n' $hyb_new|sort > "$w/hyb"
 cmp hybris/new-versions "$w/hyb"
fi
rpm -K --nosignature old/*.rpm base/*.rpm board/*.rpm kernel/*.rpm $hyb_old $hyb_new > "$w/rpmcheck"
[ "$(grep -c 'OK$' "$w/rpmcheck")" -eq "$rpm_count" ]
rpm -qp --qf '%{NEVRA}\n' board/*.rpm |sort > "$w/names"
cmp board-versions "$w/names"
[ "$(rpm -qp --qf '%{NEVRA}' kernel/*.rpm)" = "$kernel-7.2.8-1.aarch64" ]
echo "input=verified|packages=$rpm_count|device_headers=795|board_headers=40|static_deltas=10|absent_links=8"
# --test only. No switch of installed files, DB contents, mounts or services.
"$bb" timeout -k 2 25 rpm --test --noscripts --notriggers -U board/*.rpm kernel/*.rpm $hyb_new
echo "production=simulation_only|upgrade=pass"
"$bb" timeout -k 2 18 rpmdb --exportdb > "$w/headers"
db(){
 case "$root" in "$w"/upgrade|"$w"/clean) ;; *) exit 31;;esac
 [ "$PWD" = "$w/pkgs" ] && [ ! -L "$root" ] && [ -d "$root/var/lib/rpm" ] || exit 32
 [ "$(findmnt -rn -o FSTYPE --target "$root")" = tmpfs ] || exit 33
 case "$1" in
  -qa|-q) ;;
  -V) set -- "$@" --noscripts;;
  -i|-U|-e) set -- "$@" --noscripts --notriggers;;
  *) exit 34;;
 esac
 "$bb" timeout -k 2 32 rpm --root "$root" --dbpath /var/lib/rpm "$@"
}
clone(){
 root=$w/$1
 mkdir -p "$root/var/lib/rpm" "$root/etc"
 printf 'root:x:0:0::/:/bin/false\nradio:x:1001:1001::/:/bin/false\n' > "$root/etc/passwd"
 printf 'root:x:0:\nradio:x:1001:\n' > "$root/etc/group"
 "$bb" timeout -k 2 18 rpmdb --root "$root" --dbpath /var/lib/rpm --importdb < "$w/headers"
 match_headers
}
match_headers(){
 db -qa --qf "$qf" > "$w/all"
 sort "$w/all" > "$w/returned"
 cmp "$w/returned" "$w/initial.headers"
}
snapshot(){
 (
  cd "$root"
  find . -path ./var/lib/rpm -prune -o \( -type f -o -type l \) -print|sort > "$w/list"
  while read -r f;do
    if [ -L "$f" ];then printf 'link %s %s\n' "$f" "$(readlink "$f")"
    else printf '%s\n' "$f";fi
  done < "$w/list"
  "$bb" xargs stat -c '%a:%u:%g %n' < "$w/list"
  find . -path ./var/lib/rpm -prune -o -type f -print |sort | "$bb" xargs sha256sum
 ) > "$w/$1.state"
}
apply_local(){
 while read -r path;do
   case "$path" in /usr/lib/systemd/system/marble-halium-development.target.wants/*) ;;*)exit 35;;esac
   if [ -L "$root$path" ];then unlink "$root$path";fi
   [ ! -e "$root$path" ]
 done < absent
 while read -r mode path;do
   [ -f "$root$path" ] && [ ! -L "$root$path" ] || exit 36
   cp "overlay$path" "$root$path";chmod "$mode" "$root$path"
 done < modes
 chown 1001:1001 "$root/var/lib/ofono/provisioning"
 chmod 600 "$root/var/lib/ofono/provisioning"
}
names=$(cut -d' ' -f1 old-headers)
verify_board(){
 db -qa --qf '%{NEVRA}\n' |grep '^adaptation-marble-' |sort > "$w/names"
 cmp board-versions "$w/names"
 db -V $names "$kernel" $hyb_names > "$w/verify" || { head -16 "$w/verify";return 1; }
 [ ! -s "$w/verify" ] || return 1
 (
  cd "$root"
  "$bb" sha256sum -s -c "usr/lib/marble-kernel/$v/SHA256SUMS"
  [ "$(find "lib/modules/$v" -name '*.ko'|wc -l)" -eq 1393 ]
  [ "$(find usr/share usr/libexec var/lib/marble-halium -type f -name '*.ko'|wc -l)" -eq 103 ]
  [ "$(find . -name '._*'|wc -l)" -eq 0 ]
  [ "$(find . -name '*.rpmnew' -o -name '*.rpmsave'|wc -l)" -eq 0 ]
  [ "$(cat etc/sysconfig/marble-dt2w)" = enabled ]
  [ "$(stat -c %u:%g:%a var/lib/ofono/provisioning)" = 1001:1001:600 ]
  [ ! -e lib/modules/7.2.8/extra/goodix_fp.ko ]
  [ ! -e var/lib/marble-halium/wlan/assets/kernel/nf_nat.ko ]
  [ -f "usr/lib/modules/$v/kernel/drivers/media/platform/qcom/iris/qcom-iris.ko" ]
  for dir in usr/share/marble-halium/audio usr/share/marble-halium/battery usr/share/marble-halium/bluetooth usr/share/marble-halium/camera usr/share/marble-halium/nfc usr/share/marble-halium/physical-radio usr/share/marble-halium/sensors usr/share/marble-halium/vibrator usr/share/marble-native-aw88263s usr/libexec/marble-official/camera;do
   (cd "$dir";"$bb" sha256sum -s -c SHA256SUMS) || exit 39
  done
  for component in typec wlan;do
   sed 's|  /usr/|  usr/|' "usr/share/marble-halium/physical-radio/$component-modules.sha256" > "$w/refs"
   "$bb" sha256sum -s -c "$w/refs"
  done
 )
 while read -r path;do [ ! -L "$root$path" ] && [ ! -e "$root$path" ] || exit 37;done < absent
 if [ "$rpm_count" = 94 ];then
   db -q --qf '%{NEVRA}\n' $hyb_names|sort > "$w/hyb"
   cmp hybris/new-versions "$w/hyb"
   echo "15d14f2d20787b610509ed1fa8220021bc0c02b8af008061e6024313ae5a323b  $root/usr/lib64/libhybris-platformcommon.so.1.0.0" | "$bb" sha256sum -s -c -
   echo "hybris=${root##*/}|packages=6|verify=pass|new_graphics=1"
 fi
 echo "board=${root##*/}|rpm_verify=41|kernel_modules=1393|loose=103|legacy_links=0|appledouble=0|scripts=disabled|dependencies=checked"
}
shared=/usr/share/halium-overlay/vendor/etc/init/vndservicemanager.rc
halium_owner(){
 db -q --whatprovides "$shared" --qf '%{NAME}\n' > "$w/owner"
 [ "$(cat "$w/owner")" = droid-config-halium ] || return 1
 echo "71053a59906dfd3a71613e29173134573a96e2b800876bb788ea82a7cfa74110  $root$shared" | "$bb" sha256sum -s -c -
}
clone upgrade
db -U --replacepkgs old/*.rpm $hyb_old
db -V $names $hyb_names > "$w/original" || { head -12 "$w/original";exit 41; }
match_headers
apply_local
snapshot initial
echo "baseline=verified|static_files=$(wc -l < "$w/list")|overlay=10|radio=template"
if db -U --test board/*.rpm > "$w/reject" 2>&1;then exit 42;fi
grep -Fq "kernel-uname-r($v)" "$w/reject"
echo "negative=missing-kernel-rejected"
db -U --test board/*.rpm kernel/*.rpm $hyb_new
db -U board/*.rpm kernel/*.rpm $hyb_new
verify_board
halium_owner
if db -e --test "$kernel" > "$w/reject" 2>&1;then exit 43;fi
grep -Fq "kernel-uname-r($v)" "$w/reject"
echo "negative=early-kernel-removal-rejected"
db -U --oldpackage --test old/*.rpm $hyb_old
db -U --oldpackage old/*.rpm $hyb_old
db -e --test "$kernel"
db -e "$kernel"
match_headers
apply_local
snapshot restored
cmp "$w/initial.state" "$w/restored.state" || { "$bb" diff -u "$w/initial.state" "$w/restored.state"|head -25;exit 44; }
echo "rollback=verified|headers=795|static_state=$(sha256sum "$w/restored.state"|cut -d' ' -f1)|old_abi=restored"
clone clean
db -e --test $names "$conf"
db -e --justdb $names "$conf"
[ "$(db -qa|wc -l)" -eq 754 ]
# Recreate the one pre-existing path owned by both base and legacy board.
# An imported RPM header does not materialize its payload on its own.
mkdir -p "$root${shared%/*}"
cp "$w/upgrade$shared" "$root$shared";chmod 644 "$root$shared"
halium_owner
if [ "$rpm_count" = 94 ];then db -U --replacepkgs $hyb_old;db -V $hyb_names;fi
snapshot cleanbase
db -U --test board/*.rpm kernel/*.rpm base/*.rpm $hyb_new
db -U board/*.rpm kernel/*.rpm base/*.rpm $hyb_new
verify_board
halium_owner
db -V "$conf" || exit 47
echo template=verified
[ "$(sha256sum "$root/usr/share/marble-halium/android.conf"|cut -d' ' -f1)" = 4f3109be08f3c6576276fdb8fa65bc43d3ac57b3a37672737680cf99d6b31086 ]
db -e --test $names "$conf" "$kernel"
db -e $names "$conf" "$kernel"
if [ "$rpm_count" = 94 ];then
 db -U --test --oldpackage $hyb_old
 db -U --oldpackage $hyb_old
 db -V $hyb_names
 db -q --qf '%{NAME} %{SHA1HEADER}\n' $hyb_names |sort > "$w/hyb"
 cmp hybris/old-headers "$w/hyb"
 echo 'clean_hybris=upgrade-and-downgrade-verified|packages=6'
fi
echo after_clean_erase=$(db -qa|wc -l)
[ "$(db -qa|wc -l)" -eq 754 ]
[ ! -e "$root/lib/modules/$v" ] && [ ! -L "$root/usr/lib/modules/$v" ] || exit 46
halium_owner
snapshot afterclean
cmp "$w/cleanbase.state" "$w/afterclean.state" || { "$bb" diff -u "$w/cleanbase.state" "$w/afterclean.state" | head -20;cat "$w/list"|head -10;exit 48; }
echo "clean_static=$(wc -l < "$w/list")"
echo "clean_board=verified|base_headers=754|rpm_install_verify_erase=42|scriptlets=not_executed|os_image=not_tested"
