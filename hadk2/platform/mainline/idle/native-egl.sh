#!/bin/sh
# Use only the OEM driver and the installed libhybris default path.
# PROBE is the checked input from the existing upload-probe transport.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
umask 077
mode=preflight
bb=/usr/libexec/marble-official/busybox
p=adaptation-marble-egl-subdriver
rel=$p-0.1-1.noarch
d=/usr/libexec/droid-hybris
v=/vendor/lib64/egl/eglSubDriverAndroid.so
link=$d/system/lib64/eglSubDriverAndroid.so
egl=/usr/libexec/marble-halium-hwc2/egl-probe
key=cc61cefadcdcecf5ca2ea6ba5174dee90d920c8e8c4fb501c03958bc2dcd8436
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
[ "$(cat /proc/sys/kernel/random/boot_id)" = 717ffe79-92d6-44ea-80ed-e52a7fd3abc7 ]
[ "$(uname -r)" = 7.2.8 ]
[ "$(rpm -q adaptation-marble-native-aw88263s)" = adaptation-marble-native-aw88263s-0.1-11.aarch64 ]
[ "$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)" = 4 ]
[ "$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)" -lt 350 ]
[ "$(readlink -f /usr/libexec)" = /usr/libexec ]
[ ! -e /usr/libexec/marble-turnip ]
[ "$(findmnt -nro FSTYPE --mountpoint /run)" = tmpfs ]
echo "c9f9eadbbd1cde7f9eefa9406f4a6d087a6653240fb0a170cd68223eebb9f4c7  $PROBE
0c96bd8ca3f2302dc0187cb10408ead359c1fa6f72128d4207f026e092ac1b31  $v
a55d8dfff9e9c8964371271c9e353d0912200e8c86c686cd15e6a09b313e016d  $egl"|sha256sum -c -
rpm -K --nosignature "$PROBE"
rpm -qp --qf 'candidate=%{NEVRA}|%{SHA1HEADER}\n' "$PROBE"
[ "$(rpm -qp --qf '%{NEVRA}' "$PROBE")" = "$rel" ]
[ "$(rpm -qpl "$PROBE"|wc -l)" = 4 ]
[ "$(rpm -qp --qf '[%{FILELINKTOS}]' "$PROBE")" = "$v" ]
[ -z "$(rpm -qp --triggers "$PROBE")" ] && [ -z "$(rpm -qp --filetriggers "$PROBE")" ]
[ "$(rpm -q libhybris)" = libhybris-0.0.5.58-1.14.1.bso.aarch64 ]
rpm -V --noscripts libhybris libhybris-libEGL libhybris-libGLESv2
keep(){
 echo "boot=$(cat /proc/sys/kernel/random/boot_id)|android=$(lxc-info -n android -pH)"
 for n in lipstick sensorfwd mce dsme-server pulseaudio usb_moded;do
  pid=$(pidof "$n") ||return 1
  echo "service=$n|pid=$pid|ticks=$(awk '{print $22}' "/proc/$pid/stat")"
 done
 awk -v i="$(stat -Lc %i "$v")" '$2~/x/ && $5==i && $6=="/android/vendor/lib64/egl/eglSubDriverAndroid.so" {n++}
 $2~/x/ && $6~/libEGL_adreno[.]so$/{a++}
 $2~/x/ && $6~/libgallium|libvulkan_freedreno/{m++}
 END{if(n!=1||a!=1||m)exit 25;print "lipstick=adreno|vendor_helper=1|alternate=0"}' "/proc/$(pidof lipstick)/maps"
}
query(){ rpm -qa --qf '%{NEVRA}|%{SHA1HEADER}\n' | sort; }
unchanged(){ [ "$(query|awk -F'|' -v name="$rel" '$1!=name'|sha256sum|cut -c1-64)" = "$key" ]; }
present(){
 [ "$(rpm -q --qf '%{SHA1HEADER}' "$p")" = "$(rpm -qp --qf '%{SHA1HEADER}' "$PROBE")" ] &&
 rpm -V --noscripts "$p" &&
 [ "$(readlink "$link")" = "$v" ] &&
 [ "$(stat -Lc '%d:%i' "$link")" = "$(stat -Lc '%d:%i' "$v")" ] &&
 [ "$(find "$d" -mindepth 1|wc -l)" = 3 ]
}
empty(){ [ ! -e "$d" ] && [ ! -L "$d" ] && ! rpm -q "$p" >/dev/null; }
check(){
 "$bb" timeout -k 1 9 taskset -c 0 nice -n 19 runuser -u defaultuser -- env -i LC_ALL=C PATH=/usr/bin:/bin HOME=/nonexistent EGL_PLATFORM=null HYBRIS_EGLPLATFORM=null "$egl" </dev/null >"$w/out" 2>"$w/err" ||return 1
 grep -Fx 'sailfish_hybris_egl=ready|vendor=Android|version=1.5' "$w/out" ||return 1
 grep -Fx 'marble_adreno_pbuffer=ready|renderer=Adreno (TM) 730|rgba=255,64,128,255' "$w/out" ||return 1
 echo "phase=$1|stderr=$(wc -l <"$w/err")|missing=$(grep -Fxc 'library "eglSubDriverAndroid.so" not found' "$w/err"||:)"
 case "$1" in
  stock) [ "$(cat "$w/err")" = 'library "eglSubDriverAndroid.so" not found' ];;
  fixed) [ ! -s "$w/err" ];;
  *)return 1;;
 esac
}
before=$(keep)
echo "$before"
unchanged
w=$(mktemp -d /run/mbl-adreno.XXXXXXXX)
case "$w" in /run/mbl-adreno.????????) ;; *)exit 11;;esac
pending=0
finish(){
 rc=$?
 trap - EXIT HUP INT TERM
 if [ "$pending" = 1 ];then
  if present;then rpm -e --noscripts --notriggers "$p" ||rc=80;fi
  empty ||rc=81
 fi
 rm -rf -- "$w"
 unchanged && [ "$before" = "$(keep)" ] ||rc=82
 echo "clean=$rc|boot=$(cat /proc/sys/kernel/random/boot_id)|power=$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)"
 exit "$rc"
}
trap finish EXIT
trap 'exit 91' HUP INT TERM
case "$mode" in
 preflight|install)
  empty
  rpm -i --test --notriggers "$PROBE"
  check stock
  if [ "$mode" = install ];then
   [ "$before" = "$(keep)" ] && empty ||exit 40
   pending=1
   rpm -i --notriggers "$PROBE"
   present
   rpm -e --test --noscripts --notriggers "$p"
   check fixed
   sleep .4
   check fixed
   unchanged
   [ "$before" = "$(keep)" ]
   echo "installed=$rel|rollback_test=pass|other_headers=797|headers=$(query|sha256sum|cut -c1-64)"
   pending=0
  fi;;
 undo)
  present
  rpm -e --test --noscripts --notriggers "$p"
  rpm -e --noscripts --notriggers "$p"
  empty
  check stock;;
 verify) present;check fixed;;
 *)exit 35;;
esac
