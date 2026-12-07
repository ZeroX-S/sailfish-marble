#!/bin/sh
# PID 1 in the Apple HVF fixture with the matched kernel. This guest has no phone devices.
set -eu
export PATH=/bin:/sbin
export LC_ALL=C
fixture=/fixture
image=/hal-image
views=/mnt/marble-hal
jail=/android
fp=/fingerprint
camera_stagefright=lib64/libstagefright_foundation.so
partitions='system vendor system_ext'
data_loop=
hash_loop=
tamper_loop=
dm=marble-hal-test
bad=marble-hal-tamper
step=bootstrap

cleanup()
{
    # umount only explicit mountpoints and unwind in reverse order.
    result=0
    for point in "$jail/vendor/$camera_stagefright" \
        "$fp/proc" "$jail/proc" "$jail/system_ext" "$jail/vendor" "$jail/system" \
        "$views/system_ext" "$views/vendor" "$views/system" "$image"; do
        if mountpoint -q "$point"; then umount "$point" || result=1; fi
    done
    for name in "$bad" "$dm"; do
        if dmsetup info "$name" >/dev/null 2>&1; then
            dmsetup remove --noudevsync "$name" || result=1
        fi
    done
    for loop in "$tamper_loop" "$hash_loop" "$data_loop"; do
        [ -z "$loop" ] || /bin/losetup -d "$loop" || result=1
    done
    if mountpoint -q "$fixture"; then umount "$fixture" || result=1; fi
    if mountpoint -q /tmp; then umount /tmp || result=1; fi
    return "$result"
}

finish()
{
    rc=$?
    trap - EXIT
    if [ "$rc" != 0 ]; then
        echo "MARBLE_STANDALONE_HAL_QEMU_FAIL step=$step status=$rc"
        cleanup || :
    fi
    sync
    poweroff -f
}

trap finish EXIT
mkdir -p "$fixture" "$image" "$views" "$jail" "$fp" /tmp /proc /sys /dev
mount -t devtmpfs devtmpfs /dev
mount -t proc proc /proc
mount -t sysfs sysfs /sys
test "$(uname -r)" = 5.10.245-gki-g992742f9cdcc
printf 'matched_kernel=%s\n' "$(uname -r)"
timeout=25
while [ ! -b /dev/sda ] && [ "$timeout" -gt 0 ]; do
    sleep 1
    timeout=$((timeout - 1))
done
test -b /dev/sda
mount -t ext4 -o ro,noload,nodev,nosuid /dev/sda "$fixture"
mount -t tmpfs -o mode=0700,size=1500m,nodev,nosuid tmpfs /tmp

step=manifest
manifest=$fixture/marble-hal.manifest
value()
{
    awk -F= -v k="$1" '$1 == k && NF == 2 {v=$2; n++} END {if(n == 1) print v; else exit 1}' "$manifest"
}
test "$(wc -l < "$manifest")" -eq 12
test "$(value FORMAT_VERSION)" = 1
test "$(value FSTYPE)" = erofs
test "$(value SOURCE_PROFILE)" = lineage-22.2-20251007-marble
data_bs=$(value DATA_BLOCK_SIZE)
hash_bs=$(value HASH_BLOCK_SIZE)
blocks=$(value DATA_BLOCKS)
sectors=$(value DATA_SECTORS)
alg=$(value HASH_ALG)
root_hash=$(value ROOT_HASH)
salt=$(value SALT)
test "$data_bs" = 4096
test "$hash_bs" = 4096
test "$alg" = sha256
printf '%s\n' "$blocks" "$sectors" | awk '!/^[1-9][0-9]*$/ {exit 1}'
test "$((blocks * 8))" = "$sectors"
test "$(stat -c %s "$fixture/marble-hal.erofs")" -eq "$((blocks * data_bs))"
for hash in "$root_hash" "$salt" "$(value EROFS_SHA256)" "$(value VERITY_SHA256)"; do
    printf '%s\n' "$hash" | grep -Eq '^[0-9a-f]{64}$'
done
(
    cd "$fixture"
    printf '%s  %s\n' "$(value EROFS_SHA256)" marble-hal.erofs "$(value VERITY_SHA256)" marble-hal.verity |
        sha256sum -c -
)
step=verity
map()
{
    name=$1 device=$2
    dmsetup create --noudevsync --readonly "$name" \
        --table "0 $sectors verity 1 $device $hash_loop $data_bs $hash_bs $blocks 0 $alg $root_hash $salt"
    dmsetup mknodes "$name"
}
data_loop=$(/bin/losetup -r -f --show "$fixture/marble-hal.erofs")
hash_loop=$(/bin/losetup -r -f --show "$fixture/marble-hal.verity")
map "$dm" "$data_loop"
test "$(blockdev --getro "$data_loop")" = 1
test "$(blockdev --getro "$hash_loop")" = 1
test "$(blockdev --getro "/dev/mapper/$dm")" = 1
test "$(blockdev --getsz "/dev/mapper/$dm")" = "$sectors"
dmsetup table --showkeys "$dm"
dd if="/dev/mapper/$dm" of=/dev/null bs=1M
mount -t erofs -o ro,nodev,nosuid "/dev/mapper/$dm" "$image"
for part in $partitions; do
    mkdir "$views/$part" "$jail/$part"
    mount --bind "$image/$part" "$views/$part"
done
for point in "$image" "$views/system" "$views/vendor" "$views/system_ext"; do
    awk -v point="$point" '$5 == point && ("," $6 ",") ~ /,ro,/ && ("," $6 ",") ~ /,nosuid,/ && ("," $6 ",") ~ /,nodev,/ && / - erofs / {print; found=1} END {exit !found}' /proc/self/mountinfo
done
if touch "$views/vendor/.write-test" 2>/tmp/write-error; then exit 1; fi
grep -i 'Read-only file system' /tmp/write-error

step=closure
test -s "$views/system/system/build.prop"
test "$(stat -c '%a:%u:%g' "$views/vendor/bin")" = 751:0:2000
mount --bind "$views/system/system" "$jail/system"
mount --bind "$views/vendor" "$jail/vendor"
mount --bind "$views/system_ext" "$jail/system_ext"
mkdir -p "$jail/apex/com.android.runtime/bin" "$jail/apex/com.android.runtime/lib64" "$jail/proc"
ln -s /system/bin/bootstrap/linker64 "$jail/apex/com.android.runtime/bin/linker64"
ln -s /system/lib64/bootstrap "$jail/apex/com.android.runtime/lib64/bionic"
ln -s /system/etc "$jail/etc"
mount -t proc -o ro,nodev,nosuid,noexec proc "$jail/proc"
(
    cd "$views"
    while read -r kind mode uid gid size hash path arrow target; do
        case "$kind" in
            '#'|'') continue ;;
            l) test -L "$path" && test "$(readlink "$path")" = "$target" || exit 1 ;;
            d) test -d "$path" || exit 1 ;;
            f) test -f "$path" && test "$(stat -c %s "$path")" = "$size" || exit 1 ;;
            *) exit 1 ;;
        esac
            test "$(stat -c '%a %u %g' "$path")" = "${mode#0} $uid $gid" || {
                echo "inode metadata mismatch $path expected=$mode:$uid:$gid got=$(stat -c '%a:%u:%g' "$path")"
                exit 1
            }
    done < "$fixture/closure-manifest.txt"
    check-xattrs /xattrs
    awk '$1=="f" {print $6 "  " $7}' "$fixture/closure-manifest.txt" | sha256sum -c - >/tmp/file-checks
)
printf 'contents_sha256_ok=%s\n' "$(wc -l </tmp/file-checks)"
mkdir "$jail/bin"
cp /bin/busybox "$jail/bin/busybox"
while read -r state path; do
    case "$state" in
        runtime) test -L "$jail$path" ;;
        image) /bin/chroot "$jail" /bin/busybox test -e "$path" || { echo "unresolved link $path"; exit 1; } ;;
        *) exit 1 ;;
    esac
done < "$fixture/symlinks"
while read -r domain count; do
    printf 'domain=%s closure_entries=%s verified_bytes=all\n' "$domain" "$count"
done < "$fixture/domains"

step=bionic
ld=/system/bin/bootstrap/linker64
base=/vendor/lib64:/system/lib64/bootstrap:/system/lib64:/system_ext/lib64
wide=/vendor/lib64:/vendor/lib64/hw:/system/lib64/bootstrap:/system/lib64:/system_ext/lib64
env -i PATH=/system/bin:/vendor/bin ANDROID_ROOT=/system ANDROID_DATA=/data \
    LD_LIBRARY_PATH="$base" /bin/chroot "$jail" "$ld" --help
while read -r profile executable; do
    case "$profile" in base) search=$base ;; wide) search=$wide ;; *) exit 1 ;; esac
    echo "bionic_list=$executable profile=$profile"
    env -i PATH=/system/bin:/vendor/bin ANDROID_ROOT=/system ANDROID_DATA=/data \
        LD_LIBRARY_PATH="$search" /bin/chroot "$jail" "$ld" --list "$executable"
done < "$fixture/loader-roots"
plugin_host=/vendor/bin/sscrpcd
if [ -x /camera-frame-probe ]; then
    cp /camera-frame-probe "$jail/camera-frame-probe"
    plugin_host=/camera-frame-probe
    sha256sum /camera-frame-probe
    echo "bionic_list=/camera-frame-probe profile=wide"
    env -i PATH=/system/bin:/vendor/bin LD_LIBRARY_PATH="$wide" \
        /bin/chroot "$jail" "$ld" --list /camera-frame-probe
fi
count=0
while read -r plugin; do
    if ! env -i PATH=/system/bin:/vendor/bin LD_LIBRARY_PATH="$wide" LD_PRELOAD="$plugin" \
        /bin/chroot "$jail" "$ld" --list "$plugin_host" > /tmp/plugin-check 2>&1 ||
        ! grep -Fq "=> $plugin (" /tmp/plugin-check; then
        echo "bionic_plugin_failed=$plugin"
        cat /tmp/plugin-check
        exit 1
    fi
    count=$((count + 1))
done < /plugin-roots
test "$count" -gt 0
printf 'bionic_plugin_loads=%s\n' "$count"

step=camera_plugins
cp /check-camera-loader "$jail/check-camera-loader"
camera_load()
{
    env -i PATH=/system/bin:/vendor/bin ANDROID_I18N_ROOT=/system LD_LIBRARY_PATH="$wide" \
        LD_PRELOAD="${camera_preload:-}" \
        /bin/chroot "$jail" "$ld" /check-camera-loader "$@"
}
# Match the hardware camera namespace, including its unmodified vendor Binder.
mount --bind "$jail/system/$camera_stagefright" "$jail/vendor/$camera_stagefright"
if mountpoint -q "$jail/vendor/lib64/libbinder.so"; then
    echo 'bionic_camera_failed=vendor-binder-overmounted'
    exit 1
fi
for soc in sm8450 fillmore; do
    settings=vendor/lib64/com.qti.settings.$soc.so
    test -s "$views/$settings"
    sha256sum "$views/$settings"
    camera_load "/$settings" CamxSettingsOpsEntry
done
# The standalone media probes exercise the framework Binder ABI in their own processes.
(
    camera_preload=/system/lib64/libbinder.so
    camera_load /system/lib64/libmedia.so
    camera_load /vendor/lib64/libmis_plugin_morpho.so
)
umount "$jail/vendor/$camera_stagefright"

step=fingerprint
# The fingerprint v3 runner copies only the pinned subset and supplies its own namespace config.
mkdir -p "$fp/linkerconfig" "$fp/proc"
cp "$fixture/fingerprint-ld.config" "$fp/linkerconfig/ld.config.txt"
while read -r hash source; do
    case "$source" in system/system/*) dest=${source#system/} ;; *) dest=$source ;; esac
    mkdir -p "$fp/${dest%/*}"
    cp "$views/$source" "$fp/$dest"
done < "$fixture/fingerprint-ota-pins"
mount -t proc -o ro,nodev,nosuid,noexec proc "$fp/proc"
for executable in /vendor/bin/qseecomd /vendor/bin/hw/android.hardware.security.keymint-service-qti \
    /vendor/bin/hw/android.hardware.gatekeeper@1.0-service-qti \
    /vendor/bin/hw/android.hardware.biometrics.fingerprint-service.xiaomi; do
    echo "bionic_fingerprint_private=$executable"
    env -i PATH=/system/bin ANDROID_ROOT=/system ANDROID_DATA=/data LD_LIBRARY_PATH="$base" \
        /bin/chroot "$fp" "$ld" --list "$executable"
done

step=tamper
cp "$fixture/marble-hal.erofs" /tmp/modified.erofs
block=16
offset=$((block * data_bs))
old=$(od -An -tu1 -j "$offset" -N 1 /tmp/modified.erofs)
changed=$(printf '%03o' "$((old ^ 1))")
printf "\\$changed" | dd of=/tmp/modified.erofs bs=1 seek="$offset" conv=notrunc 2>/dev/null
tamper_loop=$(/bin/losetup -r -f --show /tmp/modified.erofs)
dd if="$tamper_loop" of=/tmp/raw-block bs="$data_bs" skip="$block" count=1
test "$(wc -c </tmp/raw-block)" -eq "$data_bs"
map "$bad" "$tamper_loop"
# Read a block that differs while using the unchanged tree and manifest root.
if dd if="/dev/mapper/$bad" of=/tmp/untrusted bs="$data_bs" skip="$block" count=1 2>/tmp/expected-error; then
    echo 'tampered block was accepted'
    exit 1
fi
test ! -s /tmp/untrusted
cat /tmp/expected-error
grep -qi 'Input/output error' /tmp/expected-error
dmesg | grep -i "data block $block is corrupted"
dmsetup status "$bad" | grep ' verity C$'
printf 'tamper=EIO block=%d offset=%d original_byte=%d changed_byte=%d\n' "$block" "$offset" "$old" "$((old ^ 1))"

step=teardown
cleanup
for point in "$fp/proc" "$jail/proc" "$jail/system_ext" "$jail/vendor" "$jail/system" \
    "$views/system_ext" "$views/vendor" "$views/system" "$image" "$fixture" /tmp; do
    if mountpoint -q "$point"; then exit 1; fi
done
test -z "$(/bin/losetup -a)"
dmsetup ls | grep -q '^No devices found$'
echo 'teardown mounts=0 dm=0 loops=0'
echo 'MARBLE_STANDALONE_HAL_QEMU_PASS'
