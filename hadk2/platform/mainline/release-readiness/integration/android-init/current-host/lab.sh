#!/bin/sh
export COPYFILE_DISABLE=1
# Only the --view-stage and --view-withdraw paths are permitted here.
set -eu
umask 077
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
case "$PWD" in /run/mbl-estage.????????) ;;*)exit 30;;esac
[ "$(readlink /proc/self/ns/mnt)" != "$(readlink /proc/1/ns/mnt)" ]
[ "$(awk 'NR>2{print $1}' /proc/net/dev)" = lo: ]
[ "$(awk '/^Cpus_allowed_list:/{print $2}' /proc/self/status)" = 0 ]
mount --make-rprivate /
mkdir ram
mount -t tmpfs -o mode=0700,size=160m,nosuid,nodev tmpfs "$PWD/ram"
[ "$(findmnt -nr -o FSTYPE --mountpoint "$PWD/ram")" = tmpfs ]
bb=/usr/libexec/marble-official/busybox
pkg=adaptation-marble-init-policy
qf='%{NEVRA}|%{SHA1HEADER}\n'
prev="$PWD/current.rpm"
next="$PWD/candidate.rpm"
echo '51c18c110f40daac9547db81ef43fc8aea68b3c06e056da5e05e0703800b4345  current.rpm
36776c6c1cd093c4513cd21190df9e7842e9b59cb285371222912aedb3253d85  candidate.rpm'|sha256sum -c -
rpm -K --nosignature current.rpm candidate.rpm
[ "$(rpm -qp --qf "$qf" "$prev")" = "$pkg-0.1-1.current1.aarch64|850c7b483cc4f6263091727c4063a7c41fcc600b" ]
[ "$(rpm -qp --qf "$qf" "$next")" = "$pkg-0.1-1.current1.kgsl1.aarch64|7843f5256fd2c57c706418676a4b5233e86c2451" ]
for type in scripts triggers filetriggers;do
 [ -z "$(rpm -qp --"$type" "$prev")" ] && [ -z "$(rpm -qp --"$type" "$next")" ] ||exit 31
done
view=$PWD/ram/try/view
root=$view/run/marble-halium
data=$view/usr/share/marble-init-policy
prep=$view/usr/libexec/marble-policy-launch/prepare.sh
mkdir -p "$view/var/lib/rpm" "$view/etc" "$root/root" "$view/proc"
chmod 755 "$root"
printf 'root:x:0:0::/root:/bin/false\n' > "$view/etc/passwd"
printf 'root:x:0:\n' > "$view/etc/group"
db(){
 [ "$view" = "$PWD/ram/try/view" ] && [ "$(readlink -f "$view")" = "$view" ] && [ ! -e "$view/bin/sh" ] &&
 [ ! -e "$view/run/systemd" ] && [ ! -e "$view/proc/self" ] ||return 34
 "$bb" timeout -k 1 12 rpm --root "$view" --dbpath /var/lib/rpm "$@"
}
rpmdb --exportdb >ram/headers
rpmdb --root "$view" --dbpath /var/lib/rpm --importdb <ram/headers
db -qa --qf "$qf"|sort >ram/orig
[ "$(wc -l < ram/orig)" = 802 ] && [ "$(sha256sum ram/orig|cut -c1-64)" = 82c6963b1c28a7005d49d6c9f2d8d0d73127ce161eee934176c6b9e3661dd44c ] ||exit 35
db -U --noscripts --notriggers --replacepkgs "$prev"
db -V --noscripts "$pkg"
db -qa --qf "$qf"|sort|cmp - ram/orig
echo 'db=current1|headers=802|verified=1'
db -U --test --noscripts --notriggers "$next"
db -U --noscripts --notriggers "$next"
db -V --noscripts "$pkg"
db -qa --qf "$qf"|sort >ram/new
[ "$(wc -l < ram/new)" = 802 ]
grep -v "^$pkg-" ram/orig >ram/other
grep -v "^$pkg-" ram/new|cmp - ram/other
[ "$(db -q "$pkg")" = "$pkg-0.1-1.current1.kgsl1.aarch64" ]
echo 'db=kgsl1|other_headers=801|verified=1'
(cd "$view/usr/libexec/marble-policy-launch";sha256sum -c launcher.sha256)
# Use private regular copies, preserving source uid/gid/mode. No bind into
# the production container, no /proc mount or device node in the private root.
while read -r digest path;do
 case "$path" in /*|*..*)exit 37;;esac
 [ -f "/$path" ] && [ ! -L "/$path" ] && [ "$(sha256sum "/$path"|cut -c1-64)" = "$digest" ]
 mkdir -p "$view/${path%/*}"
 cp -p "/$path" "$view/$path"
done <"$data/board.503.sha256"
cp -p /run/marble-halium/android.conf "$root/android.conf"
printf 'androidboot.product.hardware.sku=marble androidboot.product.vendor.sku=ukee\n' >"$view/proc/cmdline"
(
 cd /run/marble-halium/root
 "$bb" sha256sum -s -c "$data/host.sha256"
 set -- init.environ.rc system/bin/on-post-data.sh system/etc/init/hw/*.rc system/etc/init/*.rc system/system_ext/etc/init/*.rc vendor/etc/init/*.rc
 [ "$#" = 217 ]
 tar --exclude='._*' --exclude='.DS_Store' -cf "$view/source.tar" "$@" vendor/lib64/hw/android.hardware.health@2.0-impl-2.1-qti.so vendor/etc/vintf/manifest_ukee.xml odm/etc/vintf/manifest_marble.xml vendor/etc/vintf/manifest/android.hardware.health@2.1.xml
)
(cd "$root/root";tar -xpf "$view/source.tar";ln -s /system/system_ext system_ext)
echo 'host=503:0|isolated=1|source_inputs=217|live_writes=0'
/bin/sh "$prep" --view-stage "$view"
out=$root/hardware-policy
cmp "$out/android.conf" /run/marble-halium/hardware-policy/android.conf
cmp "$out/health-capacity.so" /run/marble-halium/hardware-policy/health-capacity.so
(cd "$out";"$bb" sha256sum -s -c "$data/candidate.sha256")
echo 'new_view=current-output-identical|overrides=41|health=1'
/bin/sh "$prep" --view-withdraw "$view"
[ ! -e "$out" ]
# Rehearse the other observed device number in the pure staging chroot.
# Only BusyBox is executable here. No virtual or physical device is created.
mkdir "$view/bin"
cp "$bb" "$view/bin/busybox"
for n in awk cat chmod chown cmp find id mkdir mktemp mv readlink rm sh sha256sum sort stat wc;do ln -s busybox "$view/bin/$n";done
rm "$view/proc/cmdline"
rmdir "$view/proc"
chmod 700 "$root"
printf 'binder 505:1\nhwbinder 505:2\nvndbinder 505:3\n' >"$view/run/binder.nodes"
board=$view/usr/share/marble-halium/android.conf
inner(){
 env -i LC_ALL=C PATH=/usr/sbin:/usr/bin:/bin chroot "$view" /bin/sh /usr/share/marble-init-policy/stage.sh "$1"
}
negative(){
 rc=0;inner --prepare >ram/negative 2>&1 ||rc=$?
 [ "$rc" = 40 ] && grep -Fxq "stage_refused=$1" ram/negative && [ ! -e "$out" ] ||{ echo "bad_negative=$2|rc=$rc"; head -4 ram/negative;exit 40; }
 echo "rejected=$2|reason=$1"
}
printf '502\n' >"$view/run/kgsl.major"
negative board node-profile-disagree
cp old-board "$board"
negative order mixed-config
cp old-base "$root/android.conf"
inner --prepare
(cd "$out";"$bb" sha256sum -s -c "$data/candidate.sha256")
cat old-base "$data/scope.conf"|cmp - "$out/android.conf"
inner --revert
echo 'historic_view=502:0|profiles=matched|device_simulation=1'
printf '504\n' >"$view/run/kgsl.major"
negative kgsl unknown-major
printf '502\n' >"$view/run/kgsl.major"
printf '\n' >>"$root/android.conf"
negative binder extra-rule
cp old-base "$root/android.conf"
sed -i 's/502:0 rw$/502:0 rwm/' "$board"
negative board permissions-widened
rm "$view/bin/sh"
db -U --test --noscripts --notriggers --oldpackage "$prev"
db -U --noscripts --notriggers --oldpackage "$prev"
db -V --noscripts "$pkg"
db -qa --qf "$qf"|sort|cmp - ram/orig
[ ! -e "$out" ] && [ ! -e "$data/board.502.sha256" ] && [ -f "$data/board.sha256" ]
echo 'db=restored|headers=802|unchanged=1|live_lxc_started=0|triggers=0'
