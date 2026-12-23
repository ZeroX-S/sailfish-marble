#!/bin/sh
# Isolated runtime from the actual RPM transaction. No service or live library
# changes. Never instantiate another display compositor. Do not attach screens.
set -eu
umask 077
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
bb=/usr/libexec/marble-official/busybox
target=/usr/lib64/libhybris-platformcommon.so.1.0.0
orig=58d708d64ba38c990c8ca9b9e27fde917be9fe5be66a434563e2a47b6109e1bb
fixed=15d14f2d20787b610509ed1fa8220021bc0c02b8af008061e6024313ae5a323b
boot=$(cat /proc/sys/kernel/random/boot_id)
tr '\000' '\n' </proc/device-tree/compatible|grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
[ "$(uname -r)" = 7.2.8 ]
[ "$(rpm -q adaptation-marble-native-aw88263s)" = adaptation-marble-native-aw88263s-0.1-11.aarch64 ]
[ "$(rpm -q libhybris)" = libhybris-0.0.5.58-1.14.1.bso.aarch64 ]
[ "$(findmnt -rn -o FSTYPE --target /run)" = tmpfs ]
[ "$(df -Pk /run|awk 'END{print $4}')" -gt 800000 ]
linkpkg=adaptation-marble-egl-subdriver
egl=/usr/libexec/droid-hybris/system/lib64/eglSubDriverAndroid.so
case "$(sha256sum "$PROBE"|cut -d' ' -f1)" in
 1a6da14fc3fe3757d2b01a533d312c2a4e4bcdd55b299cc251ed0aa4276150af) pathrpm=;quantity=12;;
 3cdf10dd3ff4615d4e0648012de816fae0fe1cf48de9592699128a80933eb33d)
   pathrpm="path/$linkpkg-0.1-1.noarch.rpm";quantity=13
   grep -qw overlay /proc/filesystems
   [ ! -e /usr/libexec/droid-hybris ] && [ ! -L /usr/libexec/droid-hybris ] ||exit 21;;
 *) exit 22;;
esac
echo "a55d8dfff9e9c8964371271c9e353d0912200e8c86c686cd15e6a09b313e016d  /usr/libexec/marble-halium-hwc2/egl-probe"|sha256sum -c -
names=$(rpm -qa --qf '%{NAME}\n'|grep '^libhybris'|sort)
[ "$(echo "$names"|wc -l)" -eq 6 ]
state(){
 cat /proc/sys/kernel/random/boot_id
 for p in lipstick pulseaudio mce sensorfwd dsme-server;do pidof "$p"||return 1;done
 systemctl show marble-halium-camera -p MainPID -p NRestarts
 systemctl show marble-halium-hwc2-session -p ActiveState -p Result
 stat -c '%d:%i' "$target"
}
original(){
 if [ -n "$pathrpm" ];then
  [ ! -e /usr/libexec/droid-hybris ] && [ ! -L "$egl" ] ||return 1
 fi
 echo "$orig  $target"|"$bb" sha256sum -s -c - || return 1
 ino=$(stat -c %i "$target")
 awk -v ino="$ino" -v f="$target" '$5==ino && $6==f && $2~/x/{ok=1}END{exit !ok}' /proc/$(pidof lipstick)/maps || return 1
 rpm -V --noscripts $names qt5-qpa-hwcomposer-plugin
}
original
before=$(state)
w=$(mktemp -d /run/marble-hybris-trial.XXXXXXXX)
echo "run=${w##*/}|boot=$boot|lipstick=$(pidof lipstick)"
root=$w/root
qf='%{NEVRA} %{SHA1HEADER}\n'
cleanup(){
 rc=$?;trap - EXIT HUP INT TERM
 cd /
 if [ -s "$w/headers.before" ];then
  rpm -qa --qf "$qf"|sort > "$w/headers.after"
  cmp "$w/headers.before" "$w/headers.after" ||rc=85
 fi
 rm -rf -- "$w" ||rc=86
 original ||rc=87
 [ "$before" = "$(state)" ] ||rc=88
 echo "cleanup=$rc"
 [ "$rc" -ne 0 ] || echo "sailfish_test=ready|run=${w##*/}|scope=isolated-hybris-six-rpm|phone_install=0|display_takeover=0"
 exit "$rc"
}
trap cleanup EXIT
trap 'exit 2' HUP INT TERM
cd "$w"
tar -xf "$PROBE"
sha256sum -c SHA256SUMS
rpm -q --qf '%{NAME} %{SHA1HEADER}\n' $names|sort > seen
cmp old-headers seen
rpm -qp --qf '%{NEVRA}\n' new/*.rpm|sort > seen
cmp new-versions seen
if [ -n "$pathrpm" ];then
 rpm -qp --qf '%{PREIN}\n' "$pathrpm" >preflight
 /bin/sh preflight 1
 mkdir lower
fi
rpm -K --nosignature new/*.rpm old/*.rpm $pathrpm > checks
[ "$(grep -c 'OK$' checks)" -eq "$quantity" ]
rpm -qa --qf "$qf"|sort > headers.before
[ "$(wc -l < headers.before)" -eq 795 ]
"$bb" timeout -k 1 20 rpm -U --test --noscripts --notriggers new/*.rpm $pathrpm
echo 'production=simulation_only|upgrade=pass'
mkdir -p "$root/var/lib/rpm"
"$bb" timeout -k 1 20 rpmdb --exportdb > data
"$bb" timeout -k 1 20 rpmdb --root "$root" --dbpath /var/lib/rpm --importdb < data
db(){
 [ "$PWD" = "$w" ] && [ "$root" = "$w/root" ] && [ -d "$root/var/lib/rpm" ] && [ ! -L "$root" ] ||exit 31
 [ "$(findmnt -rn -o FSTYPE --target "$root")" = tmpfs ] ||exit 32
 case "$1" in
  -qa|-q) ;;
  -V) set -- "$@" --noscripts;;
  -U|-e) set -- "$@" --notriggers --noscripts;;
  *) exit 33;;
 esac
 "$bb" timeout -k 1 22 rpm --root "$root" --dbpath /var/lib/rpm "$@"
}
check_db(){
 db -qa --qf "$qf" > list
 sort list > headers.clone
 cmp headers.clone headers.before
}
check_db
db -U --replacepkgs old/*.rpm
check_db
db -V $names
rpm -ql $names|grep -E '^/usr/lib64/.+[.]so([.][0-9.]+)?$'|sort -u > paths
while read -r path;do
 if [ -L "$path" ];then [ "$(readlink "$path")" = "$(readlink "$root$path")" ];continue;fi
 cmp "$path" "$root$path"
 echo "$path"
done < paths > libraries
[ "$(wc -l < libraries)" -eq 21 ]
if db -U --test new/libhybris-0*.rpm > negative 2>&1;then exit 34;fi
grep -Fq 'libhybris = 0.0.5.58-1.14.1.bso' negative
echo 'negative=uncoordinated-upgrade-rejected'
db -U --test new/*.rpm $pathrpm
db -U new/*.rpm $pathrpm
if [ -n "$pathrpm" ];then
 db -V "$linkpkg"
 [ "$(readlink "$root$egl")" = /vendor/lib64/egl/eglSubDriverAndroid.so ]
 echo "subdriver_rpm=verified"
fi
db -V $names
db -q --qf '%{NEVRA}\n' $names|sort > actual
cmp new-versions actual
echo "$fixed  root$target"|sha256sum -c -
while read -r path;do [ "$path" = "$target" ] || cmp "$root$path" "$path";done < libraries
echo 'upgrade=verified|packages=6|objects=21|changed=1|scriptlets=disabled'
chmod 711 "$w"
chmod 755 verify window buffer
cat > inner <<'INNER'
set -eu
target=$1;mode=$2
mount --make-rprivate /
if [ "$mode" = fixed ] && [ "$3" = 13 ];then
 mount --bind /usr/libexec "$PWD/lower"
 mount -t overlay -o "ro,lowerdir=$PWD/root/usr/libexec:$PWD/lower" overlay /usr/libexec
 [ "$(stat -Lc %d:%i /vendor/lib64/egl/eglSubDriverAndroid.so)" = "$(stat -Lc %d:%i /usr/libexec/droid-hybris/system/lib64/eglSubDriverAndroid.so)" ]
fi
mount --bind "$PWD/root$target" "$target"
mount -o remount,bind,ro "$target"
[ "$(stat -c '%d:%i' "$target")" = "$(stat -c '%d:%i' "$PWD/root$target")" ]
echo mode="$mode"
sha256sum "$target"
probe(){
 /usr/libexec/marble-official/busybox timeout -k 1 9 runuser -u defaultuser -- env -i LC_ALL=C PATH=/usr/bin:/bin HOME=/nonexistent "$@" </dev/null
}
ldd -r "$target" > "ldd-$mode" 2>&1
if grep -q 'not found' "ldd-$mode";then exit 51;fi
num=$(grep -c 'undefined symbol:' "ldd-$mode"||:)
echo missing="$num"
if [ "$mode" = fixed ];then
 [ "$num" -eq 0 ]
else
 [ "$num" -eq 5 ]
 for s in unlock release allocate lock import_buffer;do grep -Fq "undefined symbol: hybris_gralloc_$s" "ldd-$mode";done
fi
ok=0;bad=0
while read -r f;do
 rc=0;probe "$PWD/verify" "$f" ||rc=$?
 if [ "$rc" -eq 0 ];then ok=$((ok+1));else
   [ "$mode" = rollback ] && [ "$f" = "$target" ] && [ "$rc" = 1 ] ||exit 53
   bad=$((bad+1))
 fi
done <libraries
probe "$PWD/verify" /usr/lib64/qt5/plugins/platforms/libhwcomposer.so
echo "summary=$mode|ok=$ok|failed=$bad"
if [ "$mode" = fixed ];then
 [ "$ok" = 21 ] && [ "$bad" = 0 ] ||exit 54
 probe "$PWD/window"
 probe "$PWD/buffer"
else [ "$ok" = 20 ] && [ "$bad" = 1 ] ||exit 55;fi
probe EGL_PLATFORM=null HYBRIS_EGLPLATFORM=null /usr/libexec/marble-halium-hwc2/egl-probe > "egl-$mode" 2>"stderr-$mode"
if [ "$3" = 13 ];then
 if [ "$mode" = fixed ];then [ ! -s "stderr-$mode" ]
 else [ "$(cat "stderr-$mode")" = 'library "eglSubDriverAndroid.so" not found' ];fi
 echo "egl_path=$mode|stderr_lines=$(wc -l < "stderr-$mode")"
fi
cat "stderr-$mode" >&2
cat "egl-$mode"
grep -Fxq 'marble_adreno_pbuffer=ready|renderer=Adreno (TM) 730|rgba=255,64,128,255' "egl-$mode"
INNER
for mode in fixed rollback;do
 if [ "$mode" = rollback ];then
  if [ -n "$pathrpm" ];then
   db -e --test "$linkpkg"
   db -e "$linkpkg"
   [ ! -L "$root$egl" ] && [ ! -e "$root/usr/libexec/droid-hybris" ] ||exit 64
  fi
  db -U --oldpackage --test old/*.rpm
  db -U --oldpackage old/*.rpm
  db -V $names
  check_db
  while read -r f;do cmp "$root$f" "$f";done <libraries
  echo 'rollback=verified|package_headers=795|files=stock'
 fi
 "$bb" timeout -k 1 45 unshare -m /bin/sh "$w/inner" "$target" "$mode" "$quantity"
 original
done
