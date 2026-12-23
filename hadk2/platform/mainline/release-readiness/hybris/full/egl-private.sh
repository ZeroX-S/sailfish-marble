#!/bin/sh
# Verify the package in a scratch RPM root and a private read-only view of
# /usr/libexec. The live mount table, packages and services never change.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
umask 077
bb=/usr/libexec/marble-official/busybox
p=adaptation-marble-egl-subdriver
d=/usr/libexec/droid-hybris
v=/vendor/lib64/egl/eglSubDriverAndroid.so
link=$d/system/lib64/eglSubDriverAndroid.so
tr '\000' '\n' </proc/device-tree/compatible |grep -Fxq xiaomi,marble
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
grep -qw overlay /proc/filesystems
echo "c9f9eadbbd1cde7f9eefa9406f4a6d087a6653240fb0a170cd68223eebb9f4c7  $PROBE" |sha256sum -c -
echo "0c96bd8ca3f2302dc0187cb10408ead359c1fa6f72128d4207f026e092ac1b31  $v" |sha256sum -c -
echo "a55d8dfff9e9c8964371271c9e353d0912200e8c86c686cd15e6a09b313e016d  /usr/libexec/marble-halium-hwc2/egl-probe"|sha256sum -c -
[ "$(rpm -qp --qf '%{NEVRA}' "$PROBE")" = "$p-0.1-1.noarch" ]
[ "$(rpm -qpl "$PROBE"|wc -l)" -eq 4 ]
rpm -K --nosignature "$PROBE"
state(){
 [ ! -e "$d" ] && [ ! -L "$d" ] ||return 1
 if rpm -q "$p" >/dev/null;then return 1;fi
 for n in lipstick pulseaudio mce;do pidof "$n" ||return 1;done
 cat /proc/sys/kernel/random/boot_id
 stat -c %d:%i /usr/libexec
}
initial=$(state)
echo boot=$(cat /proc/sys/kernel/random/boot_id)
[ "$(findmnt -rn -o FSTYPE --target /run)" = tmpfs ]
w=$(mktemp -d /run/marble-egl-rpm.XXXXXXXX)
echo run="${w##*/}"
finish(){
 rc=$?
 trap - EXIT HUP INT TERM
 cd /
 rm -rf -- "$w"
 [ "$initial" = "$(state)" ] || rc=55
 echo "cleanup=$rc"
 exit "$rc"
}
trap finish EXIT
trap 'exit 2' HUP INT TERM
cd "$w"
# %pre is a read-only identity, digest and ownership assertion.
rpm -qp --qf '%{PREIN}\n' "$PROBE" > pre
/bin/sh pre 1
rpm -i --test "$PROBE"
mkdir -p root/var/lib/rpm lower
rpmdb --exportdb > headers
rpmdb --root "$w/root" --dbpath /var/lib/rpm --importdb < headers
db(){
 [ "$PWD" = "$w" ] && [ ! -L "$w/root" ] && [ "$(findmnt -rn -o FSTYPE --target "$w/root")" = tmpfs ] ||exit 56
 "$bb" timeout -k 2 20 rpm --root "$w/root" --dbpath /var/lib/rpm "$@"
}
db -i --noscripts --notriggers "$PROBE"
db -V --noscripts "$p"
[ "$(readlink "$w/root$link")" = "$v" ]
cat > inner <<'INNER'
set -eu
v=/vendor/lib64/egl/eglSubDriverAndroid.so
link=/usr/libexec/droid-hybris/system/lib64/eglSubDriverAndroid.so
mount --make-rprivate /
mount --bind /usr/libexec "$PWD/lower"
mount -t overlay -o "ro,lowerdir=$PWD/root/usr/libexec:$PWD/lower" overlay /usr/libexec
[ "$(stat -Lc %d:%i "$v")" = "$(stat -Lc %d:%i "$link")" ]
[ "$(readlink "$link")" = "$v" ]
[ "$(findmnt -nr -o FSTYPE --target /usr/libexec)" = overlay ]
for round in 1 2 3;do
 runuser -u defaultuser -- env -i PATH=/usr/bin:/bin HOME=/nonexistent LC_ALL=C EGL_PLATFORM=null HYBRIS_EGLPLATFORM=null /usr/libexec/marble-halium-hwc2/egl-probe >out 2>err || { head err;exit 11; }
 [ ! -s err ] || { head err;exit 12; }
 grep -Fxq 'sailfish_hybris_egl=ready|vendor=Android|version=1.5' out
 grep -Fx 'marble_adreno_pbuffer=ready|renderer=Adreno (TM) 730|rgba=255,64,128,255' out
 echo "link_round=$round|search_path=default|stderr=empty"
done
INNER
"$bb" timeout -k 1 36 unshare -m sh "$w/inner"
[ "$initial" = "$(state)" ]
db -e --test "$p"
db -e --noscripts --notriggers "$p"
[ ! -e "$w/root$d" ] && [ ! -L "$w/root$link" ] || exit 30
"$bb" timeout -k 1 10 runuser -u defaultuser -- env -i PATH=/usr/bin:/bin HOME=/nonexistent LC_ALL=C EGL_PLATFORM=null HYBRIS_EGLPLATFORM=null /usr/libexec/marble-halium-hwc2/egl-probe >out 2>err
grep -Fx 'library "eglSubDriverAndroid.so" not found' err
grep -Fx 'marble_adreno_pbuffer=ready|renderer=Adreno (TM) 730|rgba=255,64,128,255' out
echo 'subdriver=isolated-pass|package_rollback=verified|phone_install=0|original_warning_reproduced=1'
