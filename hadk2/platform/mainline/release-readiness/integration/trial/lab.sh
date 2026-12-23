#!/bin/sh
set -eu
bb(){ /bin/busybox "$@"; }
. /guard
[ ! -e /dev ] && [ ! -e /home ] && [ ! -e /sys ] && [ ! -e /run/dbus ] && [ ! -e /ns/sys ]
[ -e /proc/mounts ] && [ -f /clean ]
bb sh -n /init.preview
expect(){
    label=$1
    want=$2
    shift 2
    got=0
    "$@" ||got=$?
    [ "$want" = "$got" ] ||{ echo "unexpected=$label|want=$want|got=$got";exit 54; }
    echo "test=$label|rc=$got"
}
src=/back/marble-trial9
if [ "$1" = preflight ];then
    expect cmdline 0 trial_args
    expect clean 0 trial_clean_ext4 /clean
    for file in magic error replay short;do expect "$file" 1 trial_clean_ext4 "/$file";done
    cp_arg=/proc/cmdline
    bb cp "$cp_arg" /original
    for file in stock double disabled charge separator;do
        bb cp "/$file" "$cp_arg"
        expect "args-$file" 1 trial_args
    done
    bb cp /original "$cp_arg"
    dt=/proc/device-tree/chosen/bootargs
    bb cp "$dt" /expected
    bb cp /stock "$dt"
    expect stale-dt 1 trial_args
    bb cp /expected "$dt"
    expect valid 0 trial_files "$src"
    expect no-readonly-source 32 trial_overlay
    [ ! -e /run/marble-trial/memory ]
    unit=$src/etc/systemd/system
    hold=$unit/marble-ab-mark-successful.service.d/99-offline-trial.conf
    selector=$src/usr/libexec/marble-policy-launch/select.sh
    bb mv "$hold" /keep
    expect missing-hold 12 trial_files "$src"
    bb ln -s /keep "$hold"
    expect linked-hold 12 trial_files "$src"
    bb rm "$hold"
    bb mv /keep "$hold"
    bb ln "$hold" /alias
    expect hardlinked 13 trial_files "$src"
    bb rm /alias
    bb chmod 644 "$selector"
    expect mode 13 trial_files "$src"
    bb chmod 755 "$selector"
    for fp in "$hold" "$selector" "$src/etc/marble-trial9" "$src/etc/fstab" \
        "$src/etc/modprobe.d/90-marble-ir-quarantine.conf" "$src/usr/share/marble-init-policy/base.digest" \
        "$src/usr/share/marble-native-aw88263s/SHA256SUMS" "$src/lib/modules/7.2.8-marble-hadk2/modules.dep";do
        bb cp -p "$fp" /keep
        printf Z |bb dd of="$fp" bs=1 count=1 conv=notrunc 2>/dd.err
        expect "altered-${fp##*/}" 14 trial_files "$src"
        bb mv /keep "$fp"
    done
    link=$unit/graphical.target.wants/marble-ab-mark-successful.service
    bb mv "$link" /old
    expect missing-link 15 trial_files "$src"
    bb mv /old "$link"
    bb mv "$unit/sshd.socket" /old
    expect unmasked 15 trial_files "$src"
    bb mv /old "$unit/sshd.socket"
    bb touch "$unit/home.mount"
    expect home 18 trial_files "$src"
    bb rm "$unit/home.mount"
    bb touch "$unit/droid-hal-init.service"
    expect unit-shadow 18 trial_files "$src"
    bb rm "$unit/droid-hal-init.service"
    for sub in service.d marble-.service.d marble-ab-mark-successful.service.d droid-hal-init.service.d marble-ir.service.d;do
        bb mkdir -p "$unit/$sub"
        echo '[Unit]' > "$unit/$sub/zzz-override.conf"
        expect "unexpected-$sub" 20 trial_files "$src"
        bb rm "$unit/$sub/zzz-override.conf"
    done
    bb ln -s /back "$src/run/systemd"
    expect stale-run 21 trial_files "$src"
    bb rm "$src/run/systemd"
    bb mv "$src/etc" /orig-etc
    bb ln -s /orig-etc "$src/etc"
    expect symlink-parent 11 trial_files "$src"
    bb rm "$src/etc"
    bb mv /orig-etc "$src/etc"
    expect restored 0 trial_files "$src"
    # A known test applet, distinct from all RPM executables.
    bb mkdir -m 755 "$src/bin"
    bb cp /bin/busybox "$src/bin/busybox"
    bb chmod 755 "$src/bin/busybox"
    echo 'controls=86|links=15|clean=1|mounted=0'
    exit 0
fi
case "$1" in first|second) ;;*)exit 41;;esac
# Verify noexec on the mounted lower view before creating the overlay.
raw=/run/marble-trial/source/marble-trial9
bb cmp /bin/busybox "$raw/bin/busybox"
rc=0
"$raw/bin/busybox" true 2>/denial ||rc=$?
[ "$rc" = 126 ] && bb grep -qi 'permission denied' /denial ||exit 63
expect "overlay-$1" 0 trial_overlay
trial_args
trial_files /sysroot
[ ! -e /sysroot/parent-only ] && [ ! -e /sysroot/home/persist ]
[ ! -e /sysroot/run/marble-hardware ]
[ -x /sysroot/usr/lib/systemd/systemd ] && [ -x /sysroot/usr/libexec/marble-policy-launch/select.sh ]
bb cmp /bin/busybox /sysroot/bin/busybox
for name in stock cmdline;do
    case "$name" in stock) path=/stock;want=original ;; cmdline) path=/proc/cmdline;want=candidate ;; esac
    result=$(bb chroot /sysroot /bin/busybox awk -f /usr/libexec/marble-policy-launch/select.awk < "$path")
    [ "$result" = "$want" ] ||exit 64
done
bb chroot /sysroot /lib/ld-linux-aarch64.so.1 --verify /usr/lib/systemd/systemd
echo "execute=$1|raw_denied=$rc|root_awk=original,candidate|runtime_loader_verify=0|systemd_started=0"
echo "$1" > /sysroot/home/persist
[ "$(bb cat /sysroot/home/persist)" = "$1" ] && [ ! -e "$src/home/persist" ]
echo "view=$1|type=overlay|isolated=1|discard_previous=1|access_x=1|lower_unchanged=1"
bb rm /sysroot/etc/marble-trial9
expect "changed-after-$1" 12 trial_files /sysroot
trial_files "$src"
expect "second-mount-$1" 30 trial_overlay
