#!/bin/sh
# Stock Adreno + matched libhybris. Gate all providers and preserve processes
# that have the existing inode mapped. No service, user session or boot control.
set -eu
umask 077
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
action=preflight
case "$action" in preflight|apply|restore|verify) ;; *) exit 10;;esac
bb=/usr/libexec/marble-official/busybox
target=/usr/lib64/libhybris-platformcommon.so.1.0.0
old=58d708d64ba38c990c8ca9b9e27fde917be9fe5be66a434563e2a47b6109e1bb
fixed=15d14f2d20787b610509ed1fa8220021bc0c02b8af008061e6024313ae5a323b
start=13e2f58af1efbf3a70f2ee51e70603520a3f13e977fb71f5e249485df2c83822
ef=/usr/libexec/droid-hybris/system/lib64/eglSubDriverAndroid.so
names='libhybris libhybris-libEGL libhybris-libGLESv2 libhybris-libhardware libhybris-libsync libhybris-libwayland-egl'
[ "$(id -u):$(uname -r)" = 0:7.2.8 ]
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
[ "$(cat /proc/sys/kernel/random/boot_id)" = 717ffe79-92d6-44ea-80ed-e52a7fd3abc7 ]
[ "$(rpm -q adaptation-marble-native-aw88263s)" = adaptation-marble-native-aw88263s-0.1-11.aarch64 ]
[ "$(findmnt -nro FSTYPE --mountpoint /run)" = tmpfs ]
[ "$(df -Pk /usr|awk 'END{print $4}')" -gt 230000 ]
[ "$(readlink "$ef")" = /vendor/lib64/egl/eglSubDriverAndroid.so ]
[ ! -e /usr/libexec/marble-turnip ] && [ ! -L "$target" ] && [ "$(readlink -f "$target")" = "$target" ] ||exit 11
echo "1a6da14fc3fe3757d2b01a533d312c2a4e4bcdd55b299cc251ed0aa4276150af  $PROBE
0c96bd8ca3f2302dc0187cb10408ead359c1fa6f72128d4207f026e092ac1b31  $ef
a55d8dfff9e9c8964371271c9e353d0912200e8c86c686cd15e6a09b313e016d  /usr/libexec/marble-halium-hwc2/egl-probe"|sha256sum -c -
allow(){
 [ "$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)" = 4 ] &&
 [ "$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)" -lt 350 ] &&
 [ "$(cat /sys/class/kgsl/kgsl-3d0/device/power/runtime_status)" = suspended ] &&
 [ "$(busctl --system --timeout=2 --auto-start=no call com.nokia.mce /com/nokia/mce/request com.nokia.mce.request get_call_state)" = 'ss "none" "normal"' ] &&
 [ "$(busctl --system --timeout=2 --auto-start=no call com.nokia.mce /com/nokia/mce/request com.nokia.mce.request get_tklock_mode)" = 's "locked"' ] &&
 [ -z "$(systemctl --no-legend --failed)" ]
}
preserve(){
 echo "boot=$(cat /proc/sys/kernel/random/boot_id)|android=$(lxc-info -n android -pH)"
 for svc in mce lipstick dsme-server sensorfwd pulseaudio usb_moded;do
  pid=$(pidof "$svc") ||return 1
  echo "service=$svc|pid=$pid|ticks=$(awk '{print $22}' /proc/"$pid"/stat)"
 done
 for svc in marble-halium-camera marble-halium-modem marble-official-ims ofono connman marble-ims-ipv6-policy;do
  pid=$(systemctl show "$svc" -p MainPID --value)
  [ "$pid" -gt 1 ] && [ -r "/proc/$pid/stat" ] ||return 1
  echo "service=$svc|pid=$pid|ticks=$(awk '{print $22}' "/proc/$pid/stat")"
 done
 sha256sum /etc/ld.so.cache
 awk -v f="$target" '$2~/x/ && $6==f{print "desktop_platform_inode="$5;v++} $2~/x/&&$6~/libEGL_adreno[.]so$/{a++} $2~/x/&&$6~/libhwcomposer[.]so$/{h++}END{exit(v!=1||a!=1||h!=1)}' /proc/"$(pidof lipstick)"/maps
}
allow ||exit 12
before=$(preserve)
echo "$before"
w=$(mktemp -d /run/mbl-vendor.XXXXXXXX)
case "$w" in /run/mbl-vendor.????????) ;;*)exit 13;;esac
pending=0
cd "$w"
query(){ rpm -qa --qf '%{NEVRA}|%{SHA1HEADER}\n'|sort; }
checkset(){
 rpm -q --qf '%{NEVRA}|%{SHA1HEADER}\n' $names|sort > now
 cmp "$1.list" now &&
 rpm -V --noscripts $names adaptation-marble-egl-subdriver qt5-qpa-hwcomposer-plugin &&
 [ "$(sha256sum "$target"|cut -c1-64)" = "$2" ] &&
 query > current &&
 cmp "$1.whole" current
}
# Same paths, sonames and links. Skip only the redundant ldconfig scriptlets
# and transaction triggers, so unrelated services cannot be reloaded.
transaction(){
 taskset -c 0 nice -n 19 rpm -U --noscripts --notriggers "$@"
}
fallback(){
 if checkset stock "$old";then return 0;fi
 # Roll back only this six-package group and only to the verified originals.
 rpm -q --qf '%{NEVRA}|%{SHA1HEADER}\n' $names | sort > now
 [ "$(wc -l < now)" = 6 ] && cat stock.list candidate.list > allowed &&
 [ -z "$(grep -vxFf allowed now ||:)" ] ||return 1
 transaction --test --oldpackage --replacepkgs old/*.rpm &&
 transaction --oldpackage --replacepkgs old/*.rpm && checkset stock "$old"
}
finish(){
 rc=$?
 trap - EXIT HUP TERM INT
 if [ "$pending" = 1 ];then
  if fallback;then echo 'automatic_rollback=stock';else echo 'automatic_rollback=failed';rc=80;fi
 fi
 cd /
 rm -rf -- "$w"
 [ ! -e "$w" ] && [ "$before" = "$(preserve)" ] ||rc=81
 echo "cleanup=$rc|panel=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)|boot_id=$(cat /proc/sys/kernel/random/boot_id)"
 exit "$rc"
}
trap finish EXIT
trap 'exit 87' HUP INT TERM
tar -xf "$PROBE"
"$bb" sha256sum -s -c SHA256SUMS
rpm -K --nosignature new/*.rpm old/*.rpm > checked
[ "$(grep -c 'OK$' checked)" -eq 12 ]
rpm -qp --qf '%{NEVRA}|%{SHA1HEADER}\n' old/*.rpm |sort >stock.list
rpm -qp --qf '%{NEVRA}|%{SHA1HEADER}\n' new/*.rpm |sort >candidate.list
rpm -qp --qf '%{NAME} %{SHA1HEADER}\n' old/*.rpm|sort|cmp old-headers -
cut -d '|' -f1 candidate.list|cmp new-versions -
[ "$(wc -l < stock.list)" = 6 ] && [ "$(wc -l < candidate.list)" = 6 ] ||exit 15
for setname in new old;do
 rpm -qp --qf '[%{FILENAMES}|%{FILEMODES:octal}|%{FILELINKTOS}\n]' "$setname"/*.rpm|sort > "$setname.paths"
 [ -z "$(rpm -qp --triggers "$setname"/*.rpm)" ] && [ -z "$(rpm -qp --filetriggers "$setname"/*.rpm)" ] ||exit 16
done
cmp old.paths new.paths
[ "$(wc -l < old.paths)" = 45 ]
cat candidate.list
query |grep -v '^libhybris-' > unrelated
[ "$(wc -l < unrelated)" = 792 ]
cat unrelated stock.list |sort >stock.whole
cat unrelated candidate.list |sort >candidate.whole
echo "$start  stock.whole"|sha256sum -c -
echo "header_before=$start|candidate=$(sha256sum candidate.whole|cut -c1-64)"
rpm -ql $names |grep -E '^/usr/lib64/.+[.]so([.][0-9.]+)?$'|sort -u > paths
while read -r f;do if [ ! -L "$f" ];then echo "$f";fi;done <paths > libraries
[ "$(wc -l <libraries)" = 21 ]
chmod 711 "$w"
chmod 755 verify window buffer
cat > session <<'SESSION'
set -eu
target=$1;mode=$2
CLIENT_BODY
[ ! -s "stderr-$mode" ]
grep -Fxq 'sailfish_hybris_egl=ready|vendor=Android|version=1.5' "egl-$mode"
grep -Fx 'marble_adreno_pbuffer=ready|renderer=Adreno (TM) 730|rgba=255,64,128,255' "egl-$mode"
echo "egl_native=$mode|stderr=0"
SESSION
fresh(){ "$bb" timeout -k 1 42 taskset -c 0 nice -n 19 sh "$w/session" "$target" "$1"; }
case "$action" in
 preflight|apply)
  checkset stock "$old"
  transaction --test new/*.rpm
  fresh rollback
  echo 'check=ready|independent=20|abi_paths=45|upgrade_test=passed'
  if [ "$action" = apply ];then
   sleep .45
   allow && [ "$before" = "$(preserve)" ] && checkset stock "$old" ||exit 24
   pending=1
   transaction new/*.rpm
   checkset candidate "$fixed"
   transaction --oldpackage --test old/*.rpm
   fresh fixed
   sleep .6
   [ "$before" = "$(preserve)" ]
   checkset candidate "$fixed"
   echo "installed=marble1|changed_elf=1|active_shell=old-inode|other_packages=792|undo=preflight-passed"
   pending=0
  fi;;
 verify)
  checkset candidate "$fixed"
  transaction --oldpackage --test old/*.rpm
  fresh fixed;;
 restore)
  checkset candidate "$fixed"
  transaction --oldpackage --test old/*.rpm
  allow ||exit 25
  transaction --oldpackage old/*.rpm
  checkset stock "$old"
  fresh rollback
  echo "restored=stock|matched=$start";;
esac
