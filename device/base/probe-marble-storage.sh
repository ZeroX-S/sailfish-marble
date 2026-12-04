#!/bin/sh
set -eu

bootconfig=${1:-/proc/bootconfig}
block_sysfs=${2:-/sys/class/block}

blocked()
{
    printf 'marble_storage=blocked|reason=%s\n' "$1"
    exit 1
}

[ -r "$bootconfig" ] || blocked missing-bootconfig
slot=$(sed -n 's/^androidboot\.slot_suffix[[:space:]]*=[[:space:]]*"_\([ab]\)"[[:space:]]*$/\1/p' "$bootconfig")
case "$slot" in
    a|b) ;;
    *) blocked invalid-slot ;;
esac

for label in userdata metadata super "boot_$slot" "vendor_boot_$slot" "dtbo_$slot" "vbmeta_$slot" "recovery_$slot"; do
    match=
    for uevent in "$block_sysfs"/*/uevent; do
        [ -r "$uevent" ] || continue
        if grep -Fqx "PARTNAME=$label" "$uevent"; then
            [ -z "$match" ] || blocked "duplicate-$label"
            match=$uevent
        fi
    done
    [ -n "$match" ] || blocked "missing-$label"
    node=$(sed -n 's/^DEVNAME=//p' "$match")
    major=$(sed -n 's/^MAJOR=//p' "$match")
    minor=$(sed -n 's/^MINOR=//p' "$match")
    case "$node" in
        ''|*[!a-zA-Z0-9._-]*) blocked "invalid-node-$label" ;;
    esac
    case "$major:$minor" in
        :*|*:|*[!0-9:]*) blocked "invalid-dev-number-$label" ;;
    esac
    printf 'marble_physical_partition=%s|devname=%s|major_minor=%s:%s\n' \
        "$label" "$node" "$major" "$minor"
done

printf 'marble_storage=ready|slot=%s|mode=physical-labels-read-only\n' "$slot"
