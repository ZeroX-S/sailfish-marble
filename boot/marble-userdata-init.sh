#!/bin/busybox sh
set -u
. /boot-support.sh
mount_early
prepare_hardware userdata

# Bootconfig is the Android 12+ handoff. Also accept the older command-line
# handoff. Duplicate values must agree and the alphabet is strictly A/B.
slot=$(
    {
        if [ -r /proc/bootconfig ]; then bb cat /proc/bootconfig; fi
        if [ -r /proc/cmdline ]; then
            bb tr ' ' '\n' < /proc/cmdline
        fi
    } | bb awk '
        /^[[:space:]]*androidboot\.slot_suffix[[:space:]]*=/ {
            sub(/^[^=]*=[[:space:]]*/, "")
            sub(/[[:space:]]*$/, "")
            if ($0 == "\"_a\"" || $0 == "\"_b\"") $0 = substr($0, 2, 2)
            if ($0 != "_a" && $0 != "_b") bad = 1
            if (seen && $0 != slot) bad = 1
            slot = $0
            seen = 1
        }
        END { if (bad || !seen) exit 1; print slot }
    '
) || rescue missing-invalid-or-conflicting-slot
trace "marble_slot=accepted|suffix=$slot"

# The hardware and the GPT test fixture use the identical device and size
# checks. Linux exposes size in units of 512 bytes even on a 4 KiB device.
device=/dev/sda33
trace 'marble_userdata=search|partname=userdata'
attempt=0
while [ "$attempt" -lt 20 ]; do
    found=$(
        bb awk -F= '
            FNR == 1 { name = "" }
            $1 == "DEVNAME" { name = $2 }
            $1 == "PARTNAME" && $2 == "userdata" { print name }
        ' /sys/class/block/*/uevent 2>/dev/null
    ) || found=
    case "$found" in
        sda33) [ ! -b "$device" ] || break ;;
        '') ;;
        *'
'*) rescue ambiguous-userdata-partition ;;
        *) rescue unexpected-userdata-device ;;
    esac
    attempt=$((attempt + 1))
    bb sleep 1
done
[ "$found" = sda33 ] && [ -b "$device" ] || rescue userdata-partition-not-found
IFS= read -r sectors < /sys/class/block/sda33/size || rescue userdata-size-unavailable
[ "$sectors" = 470183896 ] || rescue unexpected-userdata-size
trace "marble_userdata=found|device=$device|partname=userdata|sectors=$sectors"

has_expected_label() {
    # The verified initramfs has no blkid applet. ext4's 16-byte s_volume_name
    # starts at superblock offset 0x78 (absolute 1144). Compare all bytes,
    # including padding, after the kernel has identified the filesystem.
    label=$(bb dd if="$device" bs=1 skip=1144 count=16 2>/dev/null |
        bb od -An -tx1 | bb tr -d ' \n') || return 1
    [ "$label" = 7361696c666973682d726f6f74000000 ]
}

bb mount -t ext4 -o ro,noload,noatime "$device" /sysroot || rescue userdata-ext4-mount-failed
trace 'marble_userdata=validation|options=ro,noload,noatime'
validation_error=
if [ -e /sysroot/.marble-userdata-incomplete ] || [ -L /sysroot/.marble-userdata-incomplete ]; then
    validation_error=userdata-migration-incomplete
elif ! { [ ! -L /sysroot/etc/marble-userdata-root ] &&
         [ -f /sysroot/etc/marble-userdata-root ] &&
         bb grep -qx 'marble-userdata-v4' /sysroot/etc/marble-userdata-root; } &&
     ! has_expected_label; then
    validation_error=userdata-identity-invalid
elif ! validate_root ||
     ! bb chroot /sysroot /bin/sh -ec '
        grep -qx ID=sailfishos /etc/sailfish-release
        test -x /usr/local/libexec/marble-usb-ecm-setup
        test -f /etc/systemd/system/sysinit.target.wants/marble-usb-ecm.service
        for entry in dev proc sys run; do
            test -d "/$entry" && test ! -L "/$entry" || exit 1
        done
     '; then
    validation_error=userdata-standard-root-invalid
fi
bb umount /sysroot || rescue userdata-validation-unmount-failed
[ -z "$validation_error" ] || rescue "$validation_error"

bb mount -t ext4 -o rw,noatime "$device" /sysroot || rescue userdata-ext4-rw-mount-failed
printf '%s\n' "$slot" > /run/marble-slot-suffix
trace "marble_userdata=mounted|device=$device|options=rw,noatime|slot=$slot"
handoff userdata
