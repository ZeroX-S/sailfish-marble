#!/android/marble-initrd/busybox sh
set -eu
set -o pipefail

support=/android/marble-initrd
bb() { "$support/busybox" "$@"; }

target=/marble-stage
download=/marble-download
staged=/marble-userdata
copy_mount=/marble-sidecar-ram
net=/marble-net
IFS= read -r run_id < "$support/usb-probe-id"
IFS= read -r boot_id < /proc/sys/kernel/random/boot_id
IFS=' ' read -r expected_sha expected_bytes download_mib stage_mib < "$support/stage.meta"

publish() {
    line="marble_halium_phone_stage=$1|id=$run_id|boot_id=$boot_id|$2"
    printf '<5>%s\n' "$line" >/dev/kmsg
    printf '%s\n' "$line" >> "$net/www/stage.log"
    printf '%s\n' "$line" > "$net/status.new"
    bb mv "$net/status.new" "$net/www/status"
}

fail() {
    publish blocked "reason=$1" || :
    if [ "$archive_source" = sidecar ]; then
        if [ "${home_mounted:-no}" = yes ]; then
            if [ -n "${home_block:-}" ] &&
                [ "$(bb readlink /dev/sailfish/home 2>/dev/null || :)" = "/dev/$home_block" ]; then
                bb rm -f /dev/sailfish/home
            fi
            bb umount -d "$target/home" 2>/dev/null || :
        fi
        bb umount -d "$target" 2>/dev/null || :
        bb umount "$staged" 2>/dev/null || :
        if [ "$sidecar_storage" = ram-copy ]; then bb umount "$copy_mount" 2>/dev/null || :; fi
    fi
    bb sleep 12
    if [ "$archive_source" = sidecar ]; then bb reboot -f; else bb reboot -nf; fi
    exit 1
}

find_userdata() {
    userdata=
    for attempt in 1 2 3 4 5 6 7 8 9 10; do
        for info in /sys/class/block/*/uevent; do
            [ -r "$info" ] && bb grep -Fxq PARTNAME=userdata "$info" || continue
            [ -z "$userdata" ] || fail duplicate-userdata
            entry=${info%/uevent}
            userdata=/dev/${entry##*/}
        done
        [ -z "$userdata" ] || break
        bb sleep 1
    done
    [ -b "$userdata" ] || fail missing-userdata
    bb mkdir "$staged"
}

mount_sidecar_home() {
    volume=$target/var/lib/marble-halium/native-home
    [ -e "$volume" ] || [ -L "$volume" ] || return 0
    [ -d "$volume" ] && [ "$(bb readlink -f "$volume")" = "$volume" ] &&
        [ "$(bb stat -c '%u:%a' "$volume")" = 0:700 ] || fail sidecar-home-path
    image=$volume/home.ext4
    identity=$volume/identity
    [ -f "$image" ] && [ ! -L "$image" ] && [ -f "$identity" ] && [ ! -L "$identity" ] &&
        [ "$(bb stat -c '%u:%a' "$identity")" = 0:600 ] || fail sidecar-home-files
    read -r home_uuid home_bytes < "$identity" || fail sidecar-home-metadata
    [ "$(bb stat -c '%u:%a:%s' "$image")" = "0:600:$home_bytes" ] || fail sidecar-home-identity
    home_header=$(bb od -An -v -tx1 -j 1128 -N 16 "$image" | bb tr -d ' \n') || fail sidecar-home-uuid-read
    [ "${#home_header}" = 32 ] &&
        [ "$home_header" = "$(printf '%s' "$home_uuid" | bb tr -d '-')" ] || fail sidecar-home-uuid
    [ -d "$target/home" ] && [ ! -L "$target/home" ] || fail sidecar-home-mountpoint
    [ ! -e /dev/sailfish/home ] && [ ! -L /dev/sailfish/home ] || fail sidecar-home-alias-present

    bb mount -t ext4 -o loop,rw,nosuid,nodev "$image" "$target/home" || fail sidecar-home-mount
    home_mounted=yes
    numbers=$(bb awk -v home="$target/home" '$5 == home {print $3}' /proc/self/mountinfo)
    home_block=$(bb readlink -f "/sys/dev/block/$numbers") || fail sidecar-home-block
    home_block=${home_block##*/}
    case "$home_block" in loop[0-9]*) [ -b "/dev/$home_block" ] || fail sidecar-home-block ;; *) fail sidecar-home-block ;; esac
    bb mkdir -p /dev/sailfish || fail sidecar-home-device-directory
    bb ln -s "/dev/$home_block" /dev/sailfish/home || fail sidecar-home-alias
    report="marble_sidecar_home=ready|uuid=$home_uuid|device=$home_block|boot_id=$boot_id"
    printf '<5>%s\n' "$report" >/dev/kmsg
    printf '%s\n' "$report" > "$net/www/home.log"
}

copy_sidecar_to_ram() {
    copy_mib=$(((bytes + 1048575) / 1048576))
    [ "$available_kib" -ge "$(((copy_mib + 2048) * 1024))" ] || fail insufficient-sidecar-copy-memory
    bb mkdir "$copy_mount" || fail sidecar-copy-directory
    bb mount -t tmpfs -o "size=${copy_mib}m,mode=0700,nosuid,nodev,noexec" tmpfs "$copy_mount" ||
        fail sidecar-copy-tmpfs
    copy=$copy_mount/rootfs.ext4
    publish copying-sidecar "bytes=$bytes|source=read-only-userdata"
    # Direct reads leave the available memory for the RAM image and its services.
    (umask 077; bb timeout 240 "$support/busybox" dd if="$sidecar_image" of="$copy" bs=4M \
        iflag=direct,fullblock status=none) || fail sidecar-copy
    [ "$(bb stat -c %s "$copy")" = "$bytes" ] || fail sidecar-copy-size
    bb umount "$staged" || fail sidecar-copy-userdata-unmount
    [ "$(bb blockdev --getro "$userdata")" = 1 ] || fail sidecar-userdata-writable
    sidecar_image=$copy
    publish sidecar-copy-ready "bytes=$bytes|userdata=unmounted-read-only"
}

mount_sidecar() {
    IFS=' ' read -r uuid bytes android_sha < "$support/sidecar.meta" || fail sidecar-metadata
    case "$bytes" in ''|*[!0-9]*) fail sidecar-size ;; esac
    [ "$bytes" -gt 0 ] && [ "$bytes" -le 8589934592 ] || fail sidecar-size
    find_userdata
    bb cp "$support/sidecar-shutdown" "$net/.watchdog/sidecar-shutdown" || fail sidecar-shutdown
    if [ "$sidecar_storage" = ram-copy ]; then
        bb blockdev --setro "$userdata" || fail sidecar-userdata-setro
        [ "$(bb blockdev --getro "$userdata")" = 1 ] || fail sidecar-userdata-writable
        bb mount -t ext4 -o ro,noload,nosuid,nodev,noexec "$userdata" "$staged" || fail sidecar-userdata-mount
    else
        bb mount -t ext4 -o rw,noatime,nosuid,nodev,noexec "$userdata" "$staged" || fail sidecar-userdata-mount
    fi
    sidecar_image=$staged/var/lib/marble-halium-stage/5.3.0.26/sidecar-$uuid.ext4
    [ -f "$sidecar_image" ] && [ "$(bb readlink -f "$sidecar_image")" = "$sidecar_image" ] || fail sidecar-path
    [ "$(bb stat -c '%u:%a:%s' "$sidecar_image")" = "0:600:$bytes" ] || fail sidecar-file-identity
    if [ "$sidecar_storage" = ram-copy ]; then copy_sidecar_to_ram; fi
    # ext4 keeps the 16-byte UUID at offset 0x68 of its 1024-byte superblock.
    identity=$(bb od -An -v -tx1 -j 1128 -N 16 "$sidecar_image" | bb tr -d ' \n') || fail sidecar-uuid-read
    [ "$identity" = "$(printf '%s' "$uuid" | bb tr -d '-')" ] || fail sidecar-uuid

    bb mount -t ext4 -o loop,ro,noload,nosuid,nodev "$sidecar_image" "$target" || fail sidecar-readonly
    manifest=$target/etc/marble-halium/images.sha256
    [ -f "$manifest" ] && [ "$(bb readlink -f "$manifest")" = "$manifest" ] || fail sidecar-manifest-path
    printf '%s  %s\n' "$android_sha" "$manifest" | bb sha256sum -c || fail sidecar-manifest-integrity
    bb grep -Fxq 'VERSION_ID=5.3.0.26' "$target/etc/sailfish-release" || fail sidecar-release
    bb umount "$target" || fail sidecar-release-readonly
    bb mount -t ext4 -o loop,rw,suid,dev "$sidecar_image" "$target" || fail sidecar-writable
    mount_sidecar_home
    # The loop device pins its backing file after its mount is detached.
    if [ "$sidecar_storage" = ram-copy ]; then
        bb umount -l "$copy_mount" || fail sidecar-detach-copy
        printf '%s\n' "$sidecar_storage" > "$net/sidecar-storage"
    else
        bb umount -l "$staged" || fail sidecar-detach-userdata
    fi
    printf '%s\n' "$uuid" > "$net/sidecar-root"
    printf '%s\n' "${userdata##*/}" > "$net/sidecar-userdata"
    publish reading-storage "source=sidecar|uuid=$uuid|root=ext4"
}

archive_source=usb
sidecar_storage=userdata
if [ -r "$support/stage.source" ]; then
    IFS= read -r archive_source < "$support/stage.source" || fail archive-source
fi
if [ -e "$support/sidecar.storage" ]; then
    IFS= read -r sidecar_storage < "$support/sidecar.storage" || fail sidecar-storage
    [ "$archive_source:$sidecar_storage" = sidecar:ram-copy ] || fail sidecar-storage
fi
available_kib=$(bb sed -n 's/^MemAvailable:[[:space:]]*\([0-9][0-9]*\)[[:space:]]*kB$/\1/p' /proc/meminfo)
[ "$available_kib" -ge "$(((download_mib + stage_mib + 512) * 1024))" ] || fail insufficient-ram
bb mkdir "$target"

stage_archive() {
    bb mount -t tmpfs -o "size=${stage_mib}m,mode=0755,suid,dev" tmpfs "$target" || fail stage-tmpfs
    case "$archive_source" in
        usb)
            bb mkdir "$download"
            bb mount -t tmpfs -o "size=${download_mib}m,mode=0700,nosuid,nodev,noexec" tmpfs "$download" || fail download-tmpfs
            archive=$download/rootfs.cpio.gz
            publish downloading "bytes=$expected_bytes"
            bb timeout 240 "$support/busybox" wget -q -T 20 -O "$archive" \
                "http://192.168.231.2:18081/$run_id/rootfs.tar.gz" || fail transfer
            ;;
        userdata)
            find_userdata
            bb mount -t ext4 -o ro,noload,nosuid,nodev,noexec "$userdata" "$staged" || fail staged-archive-mount
            archive=$staged/var/lib/marble-halium-stage/5.3.0.26/$expected_sha.cpio.gz
            [ -f "$archive" ] && [ "$(bb readlink -f "$archive")" = "$archive" ] || fail staged-archive-path
            publish reading-storage "source=userdata|bytes=$expected_bytes"
            ;;
        *) fail archive-source ;;
    esac
    [ "$(bb stat -c %s "$archive")" = "$expected_bytes" ] || fail transfer-size
    printf '%s  %s\n' "$expected_sha" "$archive" | bb sha256sum -c || fail transfer-hash
    publish unpacking "sha256=$expected_sha"

    # Confine CPIO paths to the new tmpfs before accepting any archive members.
    bb mkdir "$target/.bootstrap"
    bb cp "$support/busybox" "$target/.bootstrap/busybox"
    (
        while :; do
            usage=$(bb df -k "$target" | bb tail -n 1)
            publish unpacking "space_kib=$usage"
            bb sleep 5
        done
    ) </dev/null &
    progress=$!
    unpack_status=0
    {
        bb gzip -dc "$archive" | bb chroot "$target" /.bootstrap/busybox cpio -idmu
    } 2> "$net/www/unpack.log" || unpack_status=$?
    kill "$progress" 2>/dev/null || :
    wait "$progress" 2>/dev/null || :
    [ "$unpack_status" = 0 ] || fail "unpack-rc-$unpack_status"
    # CPIO can replace tmpfs's initial mode with the archive's top-level mode.
    bb chmod 0755 "$target" || fail root-mode
    publish extracted "sha256=$expected_sha"
    bb rm "$target/.bootstrap/busybox"
    bb rmdir "$target/.bootstrap"
    if [ "$archive_source" = usb ]; then
        bb rm "$archive"
        bb umount "$download" || fail release-download-tmpfs
    else
        bb umount "$staged" || fail release-staged-archive
    fi
}

if [ "$archive_source" = sidecar ]; then mount_sidecar; else stage_archive; fi

bb grep -Fxq 'ID=sailfishos' "$target/etc/sailfish-release" || fail invalid-sailfish-root
[ -x "$target/usr/lib/systemd/systemd" ] || fail missing-systemd
[ -f "$target/usr/lib/systemd/system/marble-halium-qemu.target" ] || fail missing-target
[ -f "$target/etc/marble-halium/images.sha256" ] || fail missing-image-manifest
for directory in proc sys dev config marble-net; do
    [ ! -L "$target/$directory" ] || fail "symlink-$directory"
    bb mkdir -p "$target/$directory"
done
for script in marble-halium-phone-init marble-halium-qemu-witness; do
    [ ! -L "$target/$script" ] || fail "symlink-$script"
    [ ! -e "$target/$script" ] || [ -f "$target/$script" ] || fail "invalid-$script"
done
bb cp "$support/runtime-init" "$target/marble-halium-phone-init" || fail copy-runtime-init
bb cp "$support/runtime-witness" "$target/marble-halium-qemu-witness" || fail copy-runtime-witness
bb chmod 0755 "$target/marble-halium-phone-init" "$target/marble-halium-qemu-witness" || fail chmod-runtime
if [ -x "$support/debug/dropbearmulti" ]; then
    if [ "$archive_source" = sidecar ]; then
        [ ! -L "$target/marble-debug" ] || fail debug-path-linked
        bb mkdir -p "$target/marble-debug"
        bb mount -t tmpfs -o mode=0755,nosuid,nodev tmpfs "$target/marble-debug" || fail debug-tmpfs
        bb cp -a "$support/debug/." "$target/marble-debug" || fail copy-debug
    else
        [ ! -e "$target/marble-debug" ] && [ ! -L "$target/marble-debug" ] || fail debug-path-exists
        bb cp -a "$support/debug" "$target/marble-debug" || fail copy-debug
    fi
fi
for directory in config proc sys dev marble-net; do
    publish binding "mount=/$directory"
    bb mount -o rbind "/$directory" "$target/$directory" || fail "bind-$directory"
done
# Give LXC's mount namespace a real new root. A PID 1 chroot alone leaves
# lxc-attach resolving paths from the earlier initramfs mount namespace root.
publish handoff "root=switch-root|sha256=$expected_sha"
exec "$support/busybox" switch_root "$target" /marble-halium-phone-init
