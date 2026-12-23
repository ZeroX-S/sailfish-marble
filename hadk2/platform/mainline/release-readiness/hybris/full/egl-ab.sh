#!/bin/sh
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
umask 077
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
bb=/usr/libexec/marble-official/busybox
p=/usr/libexec/marble-halium-hwc2/egl-probe
v=/vendor/lib64/egl/eglSubDriverAndroid.so
echo "a55d8dfff9e9c8964371271c9e353d0912200e8c86c686cd15e6a09b313e016d  $p"|sha256sum -c -
sha256sum "$v"
stat -Lc '%d:%i:%u:%g:%a %n' /vendor/lib64/egl /vendor/lib64/egl/eglSubDriverAndroid.so /android/vendor/lib64/egl/eglSubDriverAndroid.so
[ "$(stat -Lc '%d:%i' "$v")" = "$(stat -Lc '%d:%i' /android/vendor/lib64/egl/eglSubDriverAndroid.so)" ]
owner(){
 pid=$(pidof lipstick)
 awk -v i="$(stat -Lc %i "$v")" '$2~/x/ && $5==i && $6=="/android/vendor/lib64/egl/eglSubDriverAndroid.so" {ok=1} END{exit !ok}' /proc/$pid/maps ||return 1
 echo "boot=$(cat /proc/sys/kernel/random/boot_id)|lipstick=$pid|plugin=original-mapped"
}
stamp=$(owner);echo "$stamp"
default=/usr/libexec/droid-hybris/system/lib64:/system/lib64:/odm/lib64:/vendor/lib64
"$bb" strings /usr/lib64/libhybris/linker/q.so |grep -Fx "$default"
w=$(mktemp -d /run/marble-egl-ab.XXXXXXXX)
trap 'rm -rf -- "$w"' EXIT
echo "0c96bd8ca3f2302dc0187cb10408ead359c1fa6f72128d4207f026e092ac1b31  $v"|sha256sum -c -
mkdir "$w/single";chmod 711 "$w";chmod 755 "$w/single"
ln -s "$v" "$w/single/eglSubDriverAndroid.so"
for mode in stock explicit appended single stock single appended;do
 case "$mode" in
 stock) set --;;
 explicit) set -- HYBRIS_LD_LIBRARY_PATH="$default";;
 single) set -- HYBRIS_LD_LIBRARY_PATH="$w/single:$default";;
 appended) set -- HYBRIS_LD_LIBRARY_PATH="$default:/vendor/lib64/egl";;
 esac
 "$bb" timeout -k 1 9 runuser -u defaultuser -- env -i PATH=/usr/bin:/bin HOME=/nonexistent LC_ALL=C EGL_PLATFORM=null HYBRIS_EGLPLATFORM=null "$@" "$p" >"$w/out" 2>"$w/err" || { head "$w/err";exit 3; }
 grep -Fxq 'sailfish_hybris_egl=ready|vendor=Android|version=1.5' "$w/out"
 grep -Fx 'marble_adreno_pbuffer=ready|renderer=Adreno (TM) 730|rgba=255,64,128,255' "$w/out"
 missing=$(grep -Fxc 'library "eglSubDriverAndroid.so" not found' "$w/err" || :)
 echo "mode=$mode|missing=$missing|stderr_lines=$(wc -l < "$w/err")"
 case "$mode" in
 stock|explicit) [ "$missing" = 1 ] && [ "$(wc -l < "$w/err")" -eq 1 ] ||exit 5;;
 single|appended) [ ! -s "$w/err" ] ||exit 6;;
 esac
 cat "$w/err"
done
[ "$stamp" = "$(owner)" ]
echo 'ownership=preserved'
