#!/bin/sh
# Explicit image mode for the first Marble Halium LXC boot.
set -eu

stage=/run/marble-halium
root=$stage/root
images=/var/lib/lxc/android
manifest=/etc/marble-halium/images.sha256

fail()
{
    printf 'marble_halium_mount=blocked|reason=%s\n' "$1" >&2
    exit 1
}

cleanup()
{
    [ -d "$stage" ] || return 0
    result=0
    for node in binder hwbinder vndbinder; do
        if [ "$(readlink "/dev/$node" || :)" = "$stage/binderfs/$node" ]; then
            rm "/dev/$node" || result=1
        fi
    done
    for directory in /dev/__properties__ /dev/socket /apex /vendor /system /android; do
        marker=$stage/mounts$directory
        if [ -f "$marker" ]; then
            if ! mountpoint -q "$directory" || umount -R "$directory"; then
                rm "$marker"
            else
                printf 'marble_halium_mount_cleanup=blocked|target=%s\n' "$directory" >&2
                result=1
            fi
        fi
    done
    for directory in "$root" "$stage/state" "$stage/lower" "$stage/binderfs" "$stage/graphics-dev"; do
        if mountpoint -q "$directory" && ! umount -R "$directory"; then
            printf 'marble_halium_mount_cleanup=blocked|target=%s\n' "$directory" >&2
            result=1
        fi
    done
    if [ "$result" -eq 0 ]; then
        rm -rf -- "$stage"
    fi
    return "$result"
}

check_images()
{
    [ -f "$manifest" ] && [ ! -L "$manifest" ] || fail missing-image-manifest
    for image in android-rootfs.img vendor.img; do
        [ -f "$images/$image" ] && [ ! -L "$images/$image" ] || fail "missing-$image"
    done
    awk '
        length($1) != 64 || $1 ~ /[^0-9a-f]/ || substr($0, 65, 2) != "  " { exit 1 }
        substr($0, 67) == "android-rootfs.img" { system_image++; next }
        substr($0, 67) == "vendor.img" { vendor_image++; next }
        substr($0, 67) == "odm.img" { odm_image++; next }
        { exit 1 }
        END { if (system_image != 1 || vendor_image != 1 || odm_image > 1) exit 1 }
    ' "$manifest" || fail invalid-image-manifest
    use_odm=0
    if grep -Eq '  odm\.img$' "$manifest"; then
        [ -f "$images/odm.img" ] && [ ! -L "$images/odm.img" ] || fail missing-odm.img
        use_odm=1
    fi
    (cd "$images" && sha256sum -c "$manifest") || fail image-digest-mismatch
}

mount_image()
{
    filesystem=$(blkid -p -s TYPE -o value "$1") || fail "unknown-filesystem-${1##*/}"
    case "$filesystem" in
        # The donor GSI is a journal-free ext image with extents.
        ext2|ext3|ext4) filesystem=ext4; options=loop,ro,noload,nodev,nosuid ;;
        erofs) options=loop,ro,nodev,nosuid ;;
        *) fail "unsupported-filesystem-$filesystem" ;;
    esac
    mount -t "$filesystem" -o "$options" "$1" "$2"
}

publish()
{
    source=$1
    destination=$2
    case "$destination" in
        /system|/vendor|/apex)
            if [ -L "$destination" ]; then
                [ "$(readlink "$destination")" = "/android$destination" ] ||
                    fail "unexpected-symlink-$destination"
                return
            fi ;;
    esac
    [ ! -L "$destination" ] || fail "unexpected-symlink-$destination"
    [ -d "$destination" ] && ! mountpoint -q "$destination" &&
        [ -z "$(ls -A "$destination")" ] || fail "target-not-empty-$destination"
    mkdir -p "$stage/mounts${destination%/*}"
    mount --rbind "$source" "$destination"
    touch "$stage/mounts$destination"
    mount --make-rslave "$destination"
}

stage_apex()
{
    # Use flattened APEXes when the Halium image provides them. Packaged APEX
    # files remain Android init's responsibility inside its mount namespace.
    for apex in "$root"/system/apex/com.android.*; do
        [ -d "$apex" ] && [ ! -L "$apex" ] || continue
        name=${apex##*/}
        case "$name" in
            com.android.runtime.release|com.android.runtime.debug) name=com.android.runtime ;;
            com.android.art.release|com.android.art.debug) name=com.android.art ;;
        esac
        [ ! -L "$root/apex/$name" ] || fail "unexpected-apex-symlink-$name"
        if ! mountpoint -q "$root/apex/$name"; then
            mkdir -p "$root/apex/$name"
            mount --bind "$apex" "$root/apex/$name"
        fi
    done
}

case "${1:-}" in
    stop) cleanup; exit ;;
    start) ;;
    *) exit 2 ;;
esac

[ -f /run/marble-halium-enable ] || fail missing-activation-file
[ -f /run/marble-halium-dedicated-kernel ] || fail dedicated-kernel-required
check_images
mkdir -m 0755 "$stage" || fail staging-already-exists
trap 'cleanup' EXIT
trap 'exit 1' HUP INT TERM
mkdir "$stage/lower" "$stage/root" "$stage/state"
mount_image "$images/android-rootfs.img" "$stage/lower"
[ -f "$stage/lower/system/bin/init" ] &&
    [ -r "$stage/lower/system/build.prop" ] ||
    fail android-system-as-root-layout-required
grep -qx 'ro.build.version.sdk=32' "$stage/lower/system/build.prop" ||
    fail android-system-api-is-not-32

mount -t tmpfs -o mode=0755,nosuid,nodev,size=256m tmpfs "$stage/state"
mkdir "$stage/state/root-upper" "$stage/state/root-work" "$stage/properties" "$stage/socket"
mount -t overlay -o "lowerdir=$stage/lower,upperdir=$stage/state/root-upper,workdir=$stage/state/root-work,nosuid,nodev" overlay "$root"
case "$(readlink "$root/init" || :)" in
    /system/bin/init|system/bin/init) ;;
    "") [ -x "$root/init" ] || fail android-init-missing ;;
    *) fail unexpected-android-init-path ;;
esac
for directory in apex data dev linkerconfig mnt proc sys vendor; do
    [ ! -L "$root/$directory" ] || fail "unexpected-android-symlink-$directory"
    mkdir -p "$root/$directory"
done
# Android remounts the root overlay read-only during boot. Give /data its
# own RAM-backed mount so post-fs-data can still create and chmod files.
mount -t tmpfs -o mode=0771,uid=1000,gid=1000,nosuid,nodev,size=512m tmpfs "$root/data"
mount_image "$images/vendor.img" "$root/vendor"
grep -qx 'ro.product.vendor.device=marble' "$root/vendor/build.prop" ||
    fail vendor-device-is-not-marble
grep -Eqx 'ro\.(vendor\.build\.version\.sdk|vndk\.version)=32' "$root/vendor/build.prop" ||
    fail vendor-interface-is-not-32

if [ "$use_odm" -eq 1 ]; then
    if [ -L "$root/odm" ]; then
        case "$(readlink "$root/odm")" in
            /vendor/odm|vendor/odm) rm "$root/odm" ;;
            *) fail unexpected-android-symlink-odm ;;
        esac
    fi
    [ ! -e "$root/odm" ] || [ -d "$root/odm" ] || fail invalid-android-odm
    mkdir -p "$root/odm"
    mount_image "$images/odm.img" "$root/odm"
fi

# The common Halium package supplies the LXC-compatible vendor init stanza.
vnd_overlay=/usr/share/halium-overlay/vendor/etc/init/vndservicemanager.rc
vnd_init=$root/vendor/etc/init/vndservicemanager.rc
if [ -f "$vnd_overlay" ] && [ -f "$vnd_init" ]; then
    [ ! -L "$vnd_overlay" ] && [ ! -L "$vnd_init" ] || fail unexpected-vndservicemanager-link
    [ -r "$root/system/lib64/libselinux_stubs.so" ] || fail missing-halium-selinux-stubs
    mount -o bind "$vnd_overlay" "$vnd_init"
    mount -o remount,bind,ro "$vnd_init"
fi

# Android 12.1 marks these two paths private while creating its bootstrap
# mount namespace. A directory on the overlay alone cannot change propagation.
for directory in apex linkerconfig; do
    mount -t tmpfs -o mode=0755,nosuid,nodev,size=16m tmpfs "$root/$directory"
done
stage_apex
mkdir -p /dev/__properties__ /dev/socket
publish "$root" /android
publish "$root/system" /system
publish "$root/vendor" /vendor
publish "$root/apex" /apex
publish "$stage/properties" /dev/__properties__
publish "$stage/socket" /dev/socket
touch "$stage/mounted"
trap - EXIT HUP INT TERM
printf 'marble_halium_mount=ready|system_api=32|vendor_api=32|images=read-only|userdata=tmpfs\n'
