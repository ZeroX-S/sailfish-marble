#!/bin/sh
set -eu
umask 077
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
echo boot=$(cat /proc/sys/kernel/random/boot_id)
b=/usr/libexec/marble-official/busybox
target=/usr/lib64/libhybris-platformcommon.so.1.0.0
orig=58d708d64ba38c990c8ca9b9e27fde917be9fe5be66a434563e2a47b6109e1bb
protected(){
 for n in lipstick pulseaudio mce;do pidof "$n" || return 1;done
 systemctl show marble-halium-camera.service -p MainPID
 systemctl show marble-halium-hwc2-session.service -p ActiveState -p Result
}
before=$(protected)
tr '\0' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
[ "$(rpm -q libhybris)" = libhybris-0.0.5.58-1.14.1.bso.aarch64 ]
systemctl is-active --quiet marble-halium-hwc2-session.service
echo "$orig  $target"|sha256sum -c -
w=$(mktemp -d /run/marble-hybris-buffer.XXXXXXXX)
finish(){
 rc=$?;trap - EXIT INT HUP TERM
 cd /
 rm -rf -- "$w"
 echo "$orig  $target"|sha256sum -c -||rc=80
 [ "$before" = "$(protected)" ] ||rc=81
 echo "clean_exit=$rc"
 exit "$rc"
}
trap finish EXIT
trap 'exit 2' INT HUP TERM
cd "$w"
tar -xf "$PROBE"
sha256sum -c buffer.sha256
chmod 711 "$w";chmod 755 buffer;chmod 644 fixed.so
cat > inner <<'INNER'
set -eu
mount --make-rprivate /
mount --bind "$PWD/fixed.so" "$1"
mount -o remount,bind,ro "$1"
cmp "$1" "$PWD/fixed.so"
exec runuser -u defaultuser -- env -i PATH=/usr/bin:/bin LC_ALL=C HOME=/nonexistent "$PWD/buffer"
INNER
"$b" timeout -k 2 18 unshare -m /bin/sh "$w/inner" "$target" </dev/null
