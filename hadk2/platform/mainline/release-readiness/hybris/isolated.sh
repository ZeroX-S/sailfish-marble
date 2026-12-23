#!/bin/sh
# Only a temporary test namespace sees the new library. Keep all production
# processes on the stock platformcommon library. Do not request a display.
set -eu
umask 077
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
echo boot=$(cat /proc/sys/kernel/random/boot_id)
tr '\0' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
bb=/usr/libexec/marble-official/busybox
target=/usr/lib64/libhybris-platformcommon.so.1.0.0
original=58d708d64ba38c990c8ca9b9e27fde917be9fe5be66a434563e2a47b6109e1bb
[ "$(rpm -q libhybris)" = libhybris-0.0.5.58-1.14.1.bso.aarch64 ]
pkgs=$(rpm -qa --qf '%{NAME}\n'|grep '^libhybris'|sort)
[ "$(echo "$pkgs"|wc -l)" = 6 ]
rpm -V --noscripts $pkgs qt5-qpa-hwcomposer-plugin
stock(){
 echo "$original  $target"|sha256sum -c -
 [ "$(readlink -f /usr/lib64/libhybris-platformcommon.so.1)" = "$target" ]
 ino=$(stat -c %i "$target")
 awk -v ino="$ino" -v f="$target" '$5==ino && $6==f && $2~/x/{ok=1}END{exit !ok}' /proc/$(pidof lipstick)/maps
}
ids(){
 cat /proc/sys/kernel/random/boot_id
 for n in lipstick pulseaudio mce dsme-server sensorfwd;do pidof "$n"||return 1;done
 systemctl show marble-halium-camera.service -p MainPID -p NRestarts
}
stock
before=$(ids)
w=$(mktemp -d /run/marble-hybris-link.XXXXXXXX)
cleanup(){
 rc=$?;trap - EXIT HUP INT TERM
 cd /;rm -rf -- "$w"
 stock || rc=91
 [ "$(ids)" = "$before" ] || rc=92
 echo "stock_restoration_rc=$rc"
 exit "$rc"
}
trap cleanup EXIT
trap 'exit 2' HUP INT TERM
cd "$w"
tar -xf "$PROBE"
sha256sum -c SHA256SUMS
chmod 711 "$w"
chmod 755 ./window ./verify
chmod 644 ./*.so
rpm -ql $pkgs|grep -E '^/usr/lib64/.+[.]so([.][0-9.]+)?$'|sort -u > targets
cat > inner <<'INNER'
set -eu
mode=$1; target=$2
mount --make-rprivate /
if [ "$mode" != stock ];then
 mount --bind "$PWD/$mode.so" "$target"
 mount -o remount,bind,ro "$target"
 cmp "$PWD/$mode.so" "$target"
fi
echo mode="$mode"
sha256sum "$target"
probe(){ /usr/libexec/marble-official/busybox timeout -k 1 5 runuser -u defaultuser -- env -i LC_ALL=C PATH=/usr/bin:/bin HOME=/nonexistent "$@" </dev/null; }
rc=0
ldd -r "$target" > "ldd-$mode" 2>&1||rc=$?
echo "missing=$(grep -c 'undefined symbol:' "ldd-$mode"||:)|ldd_rc=$rc"
if grep -Fq 'not found' "ldd-$mode";then cat "ldd-$mode";exit 2;fi
for sym in unlock release allocate lock import_buffer;do
 case "$mode" in
 fixed) if grep -Fq "undefined symbol: hybris_gralloc_$sym" "ldd-$mode";then exit 3;fi;;
 *) grep -Fq "undefined symbol: hybris_gralloc_$sym" "ldd-$mode";;
 esac
done
case "$mode" in
 fixed) [ "$rc" = 0 ] && ! grep -Fq 'undefined symbol:' "ldd-$mode" || exit 4;;
 *) [ "$(grep -c 'undefined symbol:' "ldd-$mode")" = 5 ];;
esac
ok=0
fail=0
while read -r f;do
 [ ! -L "$f" ] || continue
 [ -f "$f" ]
 rc=0;probe "$PWD/verify" "$f" || rc=$?
 echo "result|$f|$rc"
 if [ "$rc" = 0 ];then ok=$((ok+1));else
   [ "$f" = "$target" ] && [ "$mode" != fixed ] && [ "$rc" = 1 ] || exit 5
   fail=$((fail+1))
 fi
done <targets
probe "$PWD/verify" /usr/lib64/qt5/plugins/platforms/libhwcomposer.so
echo "summary=$mode|ok=$ok|failed=$fail"
[ "$((ok+fail))" = 21 ]
if [ "$mode" = fixed ];then
 [ "$ok" = 21 ]
 probe "$PWD/window"
else [ "$fail" = 1 ];fi
INNER
for mode in stock baseline fixed;do
 "$bb" timeout -k 2 37 unshare -m /bin/sh "$w/inner" "$mode" "$target"
 stock
done
rpm -V --noscripts $pkgs qt5-qpa-hwcomposer-plugin
echo 'isolated_libhybris=ready|real_packages_unchanged=6'
