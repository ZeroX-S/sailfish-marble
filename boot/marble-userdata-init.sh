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

# SCSI disk names depend on UFS LUN enumeration and the GPT entry index.
# Match the partition label across all disks, regardless of that numbering.
find_userdata() {
    bb awk -F= '
        function emit() { if (label == "userdata") print name }
        FNR == 1 { emit(); label = name = "" }
        $1 == "DEVNAME" { name = $2 }
        $1 == "PARTNAME" { label = substr($0, 10) }
        END { emit() }
    ' /sys/class/block/sd*/uevent 2>/dev/null
}

trace 'marble_userdata=search|partname=userdata'
attempt=0
while [ "$attempt" -lt 20 ]; do
    found=$(find_userdata) || found=
    case "$found" in
        '') ;;
        *'
'*) rescue ambiguous-userdata-partition ;;
        *)
            printf '%s\n' "$found" | bb grep -Eq '^sd[a-z]+[0-9]+$' ||
                rescue unexpected-userdata-device
            [ ! -b "/dev/$found" ] || break
            ;;
    esac
    attempt=$((attempt + 1))
    bb sleep 1
done
[ -n "$found" ] || { trace 'marble_userdata=missing|matches=0'; rescue ambiguous-userdata-partition; }
device=/dev/$found
sys=/sys/class/block/$found
[ -b "$device" ] && [ -r "$sys/partition" ] || rescue unexpected-userdata-device
IFS=: read -r major minor < "$sys/dev" || rescue userdata-devnum-unavailable
[ "$(bb stat -Lc '%t:%T' "$device")" = "$(printf '%x:%x' "$major" "$minor")" ] ||
    rescue userdata-devnum-mismatch
# Linux reports size in 512-byte sectors, including on 4 KiB disks.
IFS= read -r sectors < "$sys/size" || rescue userdata-size-unavailable
case "$sectors" in ''|*[!0-9]*) rescue unexpected-userdata-size ;; esac
[ "${#sectors}" -le 10 ] && [ "$sectors" -ge 67108864 ] && [ "$sectors" -le 4294967296 ] ||
    rescue unexpected-userdata-size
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
         bb grep -Eqx 'marble-userdata-v[45]' /sysroot/etc/marble-userdata-root; } &&
     ! has_expected_label; then
    validation_error=userdata-identity-invalid
elif ! validate_root ||
     ! bb chroot /sysroot /bin/sh -ec '
        grep -qx ID=sailfishos /etc/sailfish-release
        if ! test -x /usr/sbin/usb-moded; then
            test -x /usr/local/libexec/marble-usb-ecm-setup
            test -f /etc/systemd/system/sysinit.target.wants/marble-usb-ecm.service
        fi
        for entry in dev proc sys run; do
            test -d "/$entry" && test ! -L "/$entry" || exit 1
        done
     '; then
    validation_error=userdata-standard-root-invalid
fi
bb umount /sysroot || rescue userdata-validation-unmount-failed
[ -z "$validation_error" ] || rescue "$validation_error"
[ "$(find_userdata)" = "$found" ] || rescue ambiguous-userdata-partition

bb mount -t ext4 -o rw,noatime "$device" /sysroot || rescue userdata-ext4-rw-mount-failed
if ! printf '%s\n' "$slot" > /run/marble-slot-suffix; then
    bb umount /sysroot || :
    rescue userdata-slot-export-failed
fi
trace "marble_userdata=mounted|device=$device|options=rw,noatime|slot=$slot"
handoff userdata
