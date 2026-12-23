#!/bin/sh
export COPYFILE_DISABLE=1
# Inputs are a private scratch and a second directory containing only board
# RPM material. Refuse the real root. This entry point never starts a service.
set -eu
umask 077
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
work=$1
board=$2
case "$work:$board" in
 /run/mbl-estage.????????/ram/try:/run/mbl-estage.????????/ram/board|\
 /run/marble-light-package.????????/ram/marble-board.????????/try:/run/marble-light-package.????????/ram/marble-board.????????/upgrade|\
 /run/marble-light-package.????????/ram/marble-board.????????/try:/run/marble-light-package.????????/ram/marble-board.????????/clean) ;;
 *) exit 71;;
esac
[ "$(readlink /proc/1/ns/mnt)" != "$(readlink /proc/self/ns/mnt)" ]
[ "$(awk '/^Cpus_allowed_list:/{print $2}' /proc/self/status)" = 0 ]
[ "$(awk 'NR>2{print $1}' /proc/net/dev)" = lo: ]
[ "$(findmnt -nro FSTYPE --target "$board")" = tmpfs ]
[ "$(dirname "$work")" = "$(dirname "$board")" ]
[ ! -L "$work" ] && [ ! -e "$work" ] && [ ! -L "$board" ]
[ ! -e /run/marble-halium/hardware-policy ]
[ "$(cat /proc/1445/comm)" = init ]
mkdir "$work"
cd "$work"
here=$PWD
view=$work/view
src=/run/marble-halium/root
data=/usr/share/marble-init-policy
stage=$view/run/marble-halium
copy=$stage/root
out=$stage/hardware-policy
bb=/usr/libexec/marble-official/busybox
mkdir -p "$copy" "$view/bin" "$view/usr/share" "$view/run/marble-halium-sensors" "$view/usr/share/marble-halium" defs
cp -R "$board$data" "$view/usr/share/"
pkg=$view$data
[ -d "$pkg" ] && [ ! -L "$pkg" ]
(cd "$pkg"; "$bb" sha256sum -s -c SHA256SUMS)
for p in usr/libexec/marble-official/busybox usr/libexec/marble-official/start-android usr/libexec/marble-official/marble-halium-hwc2/prepare-sidecar-hwc2-lxc.sh usr/libexec/marble-startup/prepare-graphics.sh etc/systemd/system/droid-hal-init.service.d/zz-marble-graphics-start.conf etc/marble-halium/codec2-software/android.conf;do
    [ -f "$board/$p" ] && [ ! -L "$board/$p" ]
    mkdir -p "$view/${p%/*}"
    cp "$board/$p" "$view/$p"
done
# The HWC, sensor and Binder preparation is deliberately not repeated.
# The prepared prefix and sensor override are checked independently of the RPM.
cp /run/marble-halium-sensors/sscrpcd.rc "$view/run/marble-halium-sensors/"
cp /usr/share/marble-halium/android.conf "$view/usr/share/marble-halium/"
(cd "$view";"$bb" sha256sum -s -c "$pkg/board.sha256")
cp "$view/usr/libexec/marble-official/busybox" "$view/bin/busybox"
chmod 755 "$view/bin/busybox"
for name in awk cat chmod chown cmp find id mkdir mktemp mv readlink rm sh sha256sum sort stat wc;do
    ln -s busybox "$view/bin/$name"
done
# Reassemble the config with stat(2) data from the actual Binder nodes, no opens.
# No writes to properties, sysctls or /dev, and no execution of start-android.
base=$stage/android.conf
cp "$view/usr/share/marble-halium/android.conf" "$base"
printf '%s\n' 'lxc.include = /etc/marble-halium/codec2-software/android.conf' >> "$base"
for name in kernel/kptr_restrict vm/mmap_rnd_bits vm/mmap_rnd_compat_bits;do
    printf 'lxc.mount.entry = /proc/sys/%s proc/sys/%s none bind 0 0\n' "$name" "$name" >> "$base"
done
for node in binder hwbinder vndbinder;do
    [ -c "/dev/$node" ]
    dev=$(stat -Lc '%t:%T' "/dev/$node")
    numbers=$(printf '%d:%d' "0x${dev%:*}" "0x${dev#*:}")
    printf '%s %s\n' "$node" "$numbers" >> "$view/run/binder.nodes"
    printf 'lxc.cgroup.devices.allow = c %s rwm\nlxc.cgroup2.devices.allow = c %s rwm\n' "$numbers" "$numbers" >> "$base"
    printf 'lxc.mount.entry = /dev/%s dev/%s none bind,create=file 0 0\n' "$node" "$node" >> "$base"
done
cmp "$base" /run/marble-halium/android.conf
[ "$(stat -c %u:%g:%a "$stage")" = 0:0:700 ]
echo "configuration=byte-identical|phase=after-graphics-sensors-codec-binder|board=${board##*/}"
(
    cd "$src"
    [ "$(readlink system_ext)" = /system/system_ext ]
    for path in system system/etc system/etc/init system/etc/init/hw system/bin vendor vendor/etc vendor/etc/init system/system_ext system/system_ext/etc system/system_ext/etc/init;do
        [ -d "$path" ] && [ ! -L "$path" ] ||exit 21
    done
    set -- init.environ.rc system/bin/on-post-data.sh system/etc/init/hw/*.rc system/etc/init/*.rc system/system_ext/etc/init/*.rc vendor/etc/init/*.rc
    [ "$#" = 217 ]
    for f in "$@";do [ -f "$f" ] && [ ! -L "$f" ] ||exit 22; done
    for p in system/product/etc/init/*.rc odm/etc/init/*.rc vendor/etc/init/hw/init.unknown.rc init.unknown.rc system/bin/app_process32 system/bin/app_process64 vendor/bin/install-recovery.sh;do [ ! -e "$p" ] && [ ! -L "$p" ] ||exit 23;done
    "$bb" sha256sum -s -c "$pkg/host.sha256"
    tar --exclude='._*' --exclude='.DS_Store' -cf "$work/inputs.tar" "$@"
)
(cd "$copy"; tar -xpf "$work/inputs.tar"; ln -s /system/system_ext system_ext; "$bb" sha256sum -s -c "$pkg/host.sha256")
[ ! -e "$view/dev" ] && [ ! -e "$view/proc" ] && [ ! -e "$view/sys" ]
do_stage(){
    env -i PATH=/usr/sbin:/usr/bin:/bin LC_ALL=C chroot "$view" /bin/sh "$data/stage.sh" "$1"
}
clean(){
    [ ! -e "$out" ] && [ ! -L "$out" ]
    [ -z "$(find "$stage" -name '.policy.*' -print -quit)" ]
    [ -z "$(find "$view/run" -name 'numbers.*' -print -quit)" ]
}
refuse(){
    mode=--prepare
    if [ "$#" -eq 3 ];then mode=$3;fi
    rc=0
    do_stage "$mode" > rejection 2>&1 ||rc=$?
    if [ "$rc" != 40 ] || ! grep -Fxq "stage_refused=$2" rejection;then cat rejection; exit 31;fi
    if [ "$#" = 2 ] && [ "$2" != occupied ];then clean;fi
    echo "refused=$1|reason=$2"
}
do_stage --prepare
(cd "$out";"$bb" sha256sum -s -c "$pkg/candidate.sha256")
[ "$(wc -l < "$pkg/scope.conf")" = 41 ]
cat /run/marble-halium/android.conf "$pkg/scope.conf" |cmp - "$out/android.conf"
sha256sum "$out/android.conf" | cut -d' ' -f1 > hash
echo "synthesized=$(cat hash)|entries=41|roles=host-verified"
status=$(lxc-info -P "$work/defs" -n marble-offline --rcfile="$out/android.conf" -s -H)
[ "$status" = STOPPED ]
echo 'parser=STOPPED|executed=0'
refuse duplicate occupied
touch "$out/foreign"
refuse foreign occupied --revert
[ -e "$out/foreign" ]
rm "$out/foreign"
do_stage --revert
clean
sample=$copy/vendor/etc/init/ipacm.rc
extra=$copy/vendor/etc/init/new.rc
cp "$sample" original
printf '\n' >> "$sample"
refuse source inputs
cp original "$sample"
chmod 600 "$sample"
refuse permissions metadata
chmod 644 "$sample"
mv "$sample" removed
refuse missing count
ln -s "$src/vendor/etc/init/ipacm.rc" "$sample"
refuse symlink file-type
rm "$sample"
mv removed "$sample"
touch "$extra"
refuse extra count
rm "$extra"
touch "$copy/system/bin/app_process64"
refuse framework extra
rm "$copy/system/bin/app_process64"
sensor=$view/run/marble-halium-sensors/sscrpcd.rc
cp "$sensor" effective
cp "$copy/vendor/etc/init/vendor.sensors.sscrpcd.rc" "$sensor"
refuse raw-sensor board
cp effective "$sensor"
cp "$base" saved
sed '/^lxc.include = /d' saved > "$base"
refuse codec order
sed 's/^lxc.cgroup2.devices.allow = c 505:2 rwm$/lxc.cgroup2.devices.allow = c 505:1 rwm/' saved > "$base"
refuse binder binder
cp saved "$base"
printf 'lxc.mount.entry = tmpfs unwanted tmpfs ro 0 0\n' >> "$base"
refuse append binder
cp saved "$base"
touch "$view/run/marble-hardware"
refuse live offline-only
rm "$view/run/marble-hardware"
edit=$pkg/edits/vendor/etc/init/ipacm.rc.lines
cp "$edit" saved-edit
printf '\n' >> "$edit"
refuse package package
cp saved-edit "$edit"
# Test the late output check, after the last transform was written.
# Change only a disposable edit and its package metadata in the empty chroot.
last=$pkg/edits/vendor/etc/init/vndservicemanager.rc.lines
cp "$last" saved-last
cp "$pkg/SHA256SUMS" saved-table
printf 'add:# extra test line\n' >> "$last"
new=$(sha256sum "$last"|cut -d' ' -f1)
sed "s|^[a-f0-9]*  edits/vendor/etc/init/vndservicemanager.rc.lines$|$new  edits/vendor/etc/init/vndservicemanager.rc.lines|" saved-table > "$pkg/SHA256SUMS"
refuse late candidate
cp saved-last "$last"
cp saved-table "$pkg/SHA256SUMS"
# Exercise the dynamic Binder classes on files only. No device is created.
cp "$view/run/binder.nodes" nodes
sed 's/505:/508:/g' nodes > "$view/run/binder.nodes"
sed 's/505:/508:/g' saved > "$base"
do_stage --prepare
cat "$base" "$pkg/scope.conf" | cmp - "$out/android.conf"
echo "synthetic_device_numbers=matched|major=508|characters_created=0"
cp "$out/vendor/etc/init/ipacm.rc" copy-ipa
printf '\n' >> "$out/vendor/etc/init/ipacm.rc"
refuse owned-file occupied --revert
[ -s "$out/vendor/etc/init/ipacm.rc" ]
cp copy-ipa "$out/vendor/etc/init/ipacm.rc"
do_stage --revert
clean
cp nodes "$view/run/binder.nodes"
cp saved "$base"
do_stage --prepare
echo "$(cat hash)  $out/android.conf"|"$bb" sha256sum -s -c -
do_stage --revert
clean
cmp "$base" /run/marble-halium/android.conf
(cd "$src";"$bb" sha256sum -s -c "$pkg/host.sha256")
(cd "$copy";"$bb" sha256sum -s -c "$pkg/host.sha256")
[ "$(cat /proc/1445/comm)" = init ] && [ ! -e /run/marble-halium/hardware-policy ]
cd /
rm -rf "$work"
[ ! -e "$work" ]
echo "delivery=verified|root=${board##*/}|attempts=3|reverts=3|negative=16|scratch=removed|original=unchanged"
