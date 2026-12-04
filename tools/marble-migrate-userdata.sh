#!/bin/sh
set -eu
umask 077
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C

fail() { printf '%s\n' "marble-migrate: $*" >&2; exit 1; }

[ "$#" -eq 1 ] && [ "$1" = --yes-wipe-userdata ] ||
    fail 'Usage: marble-migrate-userdata.sh --yes-wipe-userdata'
[ "$(id -u)" -eq 0 ] || fail 'Run as root on the verified Sailfish cust system.'
for tool in unshare mount umount stat rsync blkid awk chroot find; do
    command -v "$tool" >/dev/null 2>&1 || fail "Missing $tool (install the Sailfish rsync RPM with zypper)."
done
for tool in /sbin/mkfs.ext4 /sbin/e2fsck /sbin/tune2fs; do
    [ -x "$tool" ] || fail "Missing $tool."
done

# A private mount namespace and scratch tmpfs keep mount directories and
# rsync diagnostics off the cust filesystem. /run is inherited from PID 1.
script=$(CDPATH='' cd -P "$(dirname "$0")" && pwd)/${0##*/}
if [ "$(readlink /proc/self/ns/mnt)" = "$(readlink /proc/1/ns/mnt)" ]; then
    exec unshare --mount -- /bin/sh "$script" --yes-wipe-userdata
fi
mount --make-rprivate / || fail 'Cannot make mount propagation private.'
[ "$(stat -f -c %T /run)" = tmpfs ] || fail 'Expected the boot-time /run tmpfs.'
case "$script" in /tmp/*|/mnt/*) fail 'Stage this script and hardening under /run, outside scratch mounts.' ;; esac
hardening=${script%/*}/hardening/etc/systemd
bridge_payload=${script%/*}/compat/marble-dt2w-bridge
dsme_conf=system/dsme.service.d/99-marble-idle-reboot.conf
journal_conf=journald.conf.d/99-marble-idle-reboot.conf
for config in "$dsme_conf" "$journal_conf"; do
    [ -f "$hardening/$config" ] && [ ! -L "$hardening/$config" ] ||
        fail "Missing hardening/$config beside the migration script."
done

src=/tmp/marble-src-root
dst=/mnt/marble-newroot
cust=/dev/sda31
userdata=/dev/sda33
release=5.10.245-gki-g992742f9cdcc
lock=/run/marble-userdata-migration.lock
incomplete=.marble-userdata-incomplete
mkdir "$lock" || fail 'Another migration holds the lock in /run.'
src_mounted=no
dst_mounted=no
tmp_mounted=no
mnt_mounted=no
cleanup() {
    status=$?
    trap - 0 HUP INT TERM
    set +e
    [ "$dst_mounted" = no ] || umount -n "$dst" || status=1
    [ "$src_mounted" = no ] || umount -n "$src" || status=1
    [ "$mnt_mounted" = no ] || umount -n /mnt || status=1
    [ "$tmp_mounted" = no ] || umount -n /tmp || status=1
    rmdir "$lock" || status=1
    exit "$status"
}
trap cleanup 0
trap 'exit 1' HUP INT TERM

# Authenticate the node by the kernel's block device number, not a symlink.
partition() {
    node=$1
    name=$2
    size=$3
    sys=/sys/class/block/${node##*/}
    [ -b "$node" ] && [ ! -L "$node" ] || fail "Missing direct block node $node."
    grep -Fxq "DEVNAME=${node##*/}" "$sys/uevent" &&
        grep -Fxq "PARTNAME=$name" "$sys/uevent" || fail "Wrong GPT identity for $node."
    [ "$(cat "$sys/size")" = "$size" ] || fail "Wrong size for $node."
    node_hex=$(stat -Lc '%t:%T' "$node")
    node_dev=$(printf '%d:%d' "0x${node_hex%:*}" "0x${node_hex#*:}")
    [ "$node_dev" = "$(cat "$sys/dev")" ] || fail "Device-number mismatch for $node."
}

check_userdata_free() {
    partition "$userdata" userdata 470183896
    [ "$(cat "$sys/ro")" = 0 ] || fail 'userdata is read-only.'
    [ -d "$sys/holders" ] || fail 'Cannot inspect userdata holders.'
    for holder in "$sys"/holders/*; do
        [ ! -e "$holder" ] && [ ! -L "$holder" ] || fail "userdata is held by ${holder##*/}."
    done
    # Check mount namespaces visible to root, including private service mounts.
    awk -v dev="$node_dev" '$3 == dev { busy = 1 } END { exit busy }' /proc/self/mountinfo ||
        fail 'userdata is mounted or mount information is unavailable.'
    for mounts in /proc/[0-9]*/mountinfo; do
        [ -e "$mounts" ] || continue
        if awk -v dev="$node_dev" '$3 == dev { exit 42 }' "$mounts" 2>/dev/null; then
            continue
        else
            result=$?
        fi
        [ "$result" -ne 42 ] || fail "userdata is mounted in $mounts."
        [ ! -e "$mounts" ] || fail "Cannot read $mounts to check for userdata mounts."
    done
    [ -r /proc/swaps ] || fail 'Cannot check active swap.'
    while read -r swap kind rest; do
        [ "$kind" = partition ] || continue
        [ -b "$swap" ] || fail "Cannot identify active swap device $swap."
        [ "$(stat -Lc '%t:%T' "$swap")" != "$node_hex" ] || fail 'userdata is active swap.'
    done < /proc/swaps
}

[ "$(uname -r)" = "$release" ] || fail 'Unexpected kernel release.'
[ -f /run/marble-hardware ] || fail 'Missing Marble hardware marker.'
partition "$cust" cust 4194304
cust_dev=$node_dev
awk -v dev="$cust_dev" '
    $5 == "/" && $3 == dev && $4 == "/" && $(NF-2) == "ext4" { found = 1 }
    END { exit !found }
' /proc/self/mountinfo || fail 'The running root is not the cust ext4 filesystem.'
# A nonrecursive bind is only complete when every persistent root directory
# belongs to cust. Reject extra mounts outside the explicitly excluded trees.
awk '
    $5 == "/" || $5 ~ /^\/(proc|sys|dev|run|tmp|mnt)(\/|$)/ { next }
    { print $5; extra = 1 }
    END { exit extra }
' /proc/self/mountinfo || fail 'Unmount the listed secondary mounts before migrating.'
check_userdata_free

rsync_version=$(rsync --version) || fail 'Cannot query rsync capabilities.'
printf '%s\n' "$rsync_version" | grep -Eq '(^|[ ,])ACLs([ ,]|$)' &&
    printf '%s\n' "$rsync_version" | grep -Eq '(^|[ ,])xattrs([ ,]|$)' &&
    ! printf '%s\n' "$rsync_version" | grep -Eq 'no (ACLs|xattrs)' ||
    fail 'rsync must support both ACLs and xattrs.'

check_root() {
    root=$1
    grep -qx ID=sailfishos "$root/etc/sailfish-release" &&
        grep -qx VERSION_ID=5.3.0.22 "$root/etc/sailfish-release" ||
        fail 'Missing Sailfish OS 5.3.0.22 release identity.'
    [ "$(stat -c '%a:%u:%g' "$root/usr/bin/firejail")" = 4755:0:0 ] ||
        fail 'Expected a regular firejail executable with mode 4755 and owner 0:0.'
    [ -f "$root/usr/bin/firejail" ] && [ ! -L "$root/usr/bin/firejail" ] ||
        fail 'Unexpected firejail file type.'
    for file in "lib/modules/$release/modules.dep" root/.ssh/authorized_keys \
        home/defaultuser/.local/share/system/privileged/connman/settings var/lib/rpm/Packages.db; do
        [ -s "$root/$file" ] || fail "Critical file missing or empty: $file."
    done
    chroot "$root" /bin/sh -ec '
        test -x /usr/lib/systemd/systemd
        test -f /etc/systemd/system/sysinit.target.wants/marble-usb-ecm.service
        for program in marble-hw-prep marble-usb-ecm-setup; do
            test -x "/usr/local/libexec/$program" || exit 1
        done
        test -x /usr/local/libexec/marble-dt2w-daemon ||
            test -x /usr/local/libexec/marble-dt2w-bridge || exit 1
        for dir in dev proc sys run; do
            test -d "/$dir" && test ! -L "/$dir" || exit 1
        done
    ' || fail 'Missing stock systemd, mount directories or Marble adaptation.'
    case "$(readlink "$root/etc/systemd/system/default.target")" in
        graphical.target|*/graphical.target) ;;
        *) fail 'Expected the system default.target symlink to graphical.target.' ;;
    esac
    fstab=$root/etc/fstab
    if [ -e "$fstab" ] || [ -L "$fstab" ]; then
        [ -f "$fstab" ] && [ ! -L "$fstab" ] || fail 'Unexpected fstab file type.'
        awk '/^[[:space:]]*#/ { next } $2 == "/" || /\/dev\/sda31/ { bad = 1 } END { exit bad }' "$fstab" ||
            fail 'fstab must let initramfs own the root mount and have no /dev/sda31 entries.'
    fi
}

mount -n -t tmpfs -o mode=1777,nodev,nosuid tmpfs /tmp
tmp_mounted=yes
mount -n -t tmpfs -o mode=0755,nodev,nosuid tmpfs /mnt
mnt_mounted=yes
mkdir "$src" "$dst"
mount -n --bind / "$src"
src_mounted=yes
mount -n -o remount,bind,ro,noatime "$src"
check_root "$src"
[ -x "$src/usr/local/libexec/marble-dt2w-bridge" ] ||
    { [ -f "$bridge_payload" ] && [ ! -L "$bridge_payload" ] && sh -n "$bridge_payload"; } ||
    fail 'Missing compatibility DT2W bridge beside the migration script (compat/marble-dt2w-bridge).'
if printf '%s\n' "$rsync_version" | grep -Fq 'no hardlink-symlinks'; then
    shared_link=$(find "$src" -xdev -type l -links +1 -print -quit) ||
        fail 'Cannot check for hard-linked symlinks unsupported by this rsync build.'
    [ -z "$shared_link" ] || fail "This rsync cannot preserve a hard-linked symlink: $shared_link."
fi

# Exercise the actual compiler defaults and feature names without writing.
# The block checks immediately precede the single destructive command.
/sbin/mkfs.ext4 -n -F -L sailfish-root -O ^orphan_file,^metadata_csum_seed "$userdata" >/dev/null
check_userdata_free
printf '%s\n' 'marble-migrate: formatting verified userdata /dev/sda33 (240734154752 bytes)'
/sbin/mkfs.ext4 -F -L sailfish-root -O ^orphan_file,^metadata_csum_seed "$userdata"
[ "$(blkid -p -s TYPE -o value "$userdata")" = ext4 ] &&
    [ "$(blkid -p -s LABEL -o value "$userdata")" = sailfish-root ] ||
    fail 'New filesystem identity did not verify.'
listing=$(/sbin/tune2fs -l "$userdata")
features=$(printf '%s\n' "$listing" | awk '$1 == "Filesystem" && $2 == "features:" { $1=$2=""; print }')
[ -n "$features" ] || fail 'Cannot read ext4 feature list.'
case " $features " in
    *' orphan_file '*|*' metadata_csum_seed '*) fail 'Linux 5.10-incompatible ext4 features.' ;;
esac
mount -n -t ext4 -o rw,noatime "$userdata" "$dst"
dst_mounted=yes
: > "$dst/$incomplete"
sync

copy_root() {
    rsync -aHAXx --numeric-ids --delete \
        --exclude='/proc/*' --exclude='/sys/*' --exclude='/dev/*' \
        --exclude='/run/*' --exclude='/tmp/*' --exclude='/mnt/*' \
        --exclude='/lost+found/' --exclude="/$incomplete" --exclude='/etc/marble-userdata-root' \
        "$@" "$src/" "$dst/"
}

# Reconcile changes from the initial pass, then verify content and metadata.
# A changing live tree must converge before it can be made bootable.
printf '%s\n' 'marble-migrate: copying cust with numeric ownership, ACLs, xattrs and hardlinks'
copy_root || fail 'First rsync pass failed. userdata remains incomplete.'
printf '%s\n' 'marble-migrate: reconciling and verifying the live copy'
copy_root --checksum || fail 'Reconciliation failed. userdata remains incomplete.'
copy_root --checksum --dry-run --itemize-changes > /tmp/marble-rsync-differences ||
    fail 'rsync verification failed. userdata remains incomplete.'
if [ -s /tmp/marble-rsync-differences ]; then
    sed -n '1,20p' /tmp/marble-rsync-differences >&2
    fail 'Source changed during verification. userdata remains incomplete.'
fi
check_root "$dst"
# std-v1 retired the bridge name and its unit runs marble-dt2w-daemon.
# Keep an existing bridge and restore the repo's one-shot bridge on std-v1 copies.
for dir in usr usr/local usr/local/libexec; do
    [ -d "$dst/$dir" ] && [ ! -L "$dst/$dir" ] || fail "Unexpected target directory: $dir."
done
bridge=$dst/usr/local/libexec/marble-dt2w-bridge
if [ ! -e "$bridge" ] && [ ! -L "$bridge" ]; then
    cat "$bridge_payload" > "$bridge"
    chmod 0755 "$bridge"
fi
chroot "$dst" /bin/sh -c 'test -x /usr/local/libexec/marble-dt2w-bridge' ||
    fail 'DT2W bridge path did not verify.'
for path in usr/bin/su usr/libexec/dbus-1/dbus-daemon-launch-helper; do
    [ -f "$src/$path" ] && [ -f "$dst/$path" ] || fail "Missing special executable: $path."
    [ "$(stat -Lc '%a:%u:%g' "$src/$path")" = "$(stat -Lc '%a:%u:%g' "$dst/$path")" ] ||
        fail "Special executable metadata mismatch: $path."
done
for dir in etc etc/systemd etc/systemd/system; do
    [ -d "$dst/$dir" ] && [ ! -L "$dst/$dir" ] || fail "Unexpected target directory: $dir."
done
for config in "$dsme_conf" "$journal_conf"; do
    config_dir=$dst/etc/systemd/${config%/*}
    [ ! -L "$config_dir" ] || fail "Unexpected drop-in directory link: $config_dir."
    mkdir -p "$config_dir"
    staging=$(mktemp "$config_dir/.marble-v4.XXXXXX")
    cat "$hardening/$config" > "$staging"
    chmod 0644 "$staging"
    [ ! -d "$dst/etc/systemd/$config" ] || fail "Expected file at $config."
    mv -f "$staging" "$dst/etc/systemd/$config"
done
printf '%s\n' 'marble-userdata-v4' > "$dst/etc/marble-userdata-root"
chmod 0644 "$dst/etc/marble-userdata-root"
sync
umount -n "$dst"
dst_mounted=no

check_userdata_free
status=0
/sbin/e2fsck -fy "$userdata" || status=$?
[ "$status" -le 1 ] || fail "e2fsck -fy exited $status. userdata remains incomplete."

mount -n -t ext4 -o rw,noatime "$userdata" "$dst"
dst_mounted=yes
rm "$dst/$incomplete"
sync
umount -n "$dst"
dst_mounted=no
/sbin/e2fsck -fn "$userdata" || fail 'Final unmounted read-only e2fsck failed.'
printf '%s\n' 'marble-migrate: userdata is ready for the temporary Sailfish boot test.'
