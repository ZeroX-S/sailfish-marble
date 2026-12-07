#!/bin/sh
set -eu

check=${1:?HVF audit directory required}

fail() {
    printf 'marble_v7_storage_dm0=fail|%s\n' "$1" >&2
    exit 1
}

dm=/sys/class/block/dm-0
name=marble-fingerprint-ssd
slave=sda2
[ -r "$dm/dm/name" ] && [ "$(cat "$dm/dm/name")" = "$name" ] || fail dm-0-name
[ "$(cat "$dm/dm/uuid")" = MARBLE-FINGERPRINT-SSD-V2 ] || fail dm-0-uuid
[ -e "$dm/slaves/$slave" ] || fail dm-0-slave
grep -qx 'PARTNAME=ssd' "$dm/slaves/$slave/uevent" || fail dm-0-partname
[ "$(cat /sys/class/block/dm-1/dm/name)" = marble-hal-standalone-verified ] || fail dm-1-name

if probe=$(/usr/local/libexec/marble-busybox timeout 20 env \
        QT_QPA_PLATFORM=minimal QT_QPA_GENERIC_PLUGINS= QT_QUICK_BACKEND=software \
        QT_LOGGING_TO_CONSOLE=1 QT_LOGGING_RULES='qml.debug=true;*.warning=true' \
        "$check/qmlscene" -I /usr/lib64/qt5/qml "$check/verify-storage-dm0.qml" 2>&1); then
    printf '%s\n' "$probe"
else
    printf '%s\n' "$probe" >&2
    fail memsizeinfo-probe
fi
if printf '%s\n' "$probe" | grep -Fq 'Main storage block device not auto-detected'; then
    fail memsizeinfo-autodetection
fi
flash_size=$(printf '%s\n' "$probe" | sed -n 's/^qml: mainStorageDevice=sda flashSize=\([1-9][0-9]*\)$/\1/p')
case $flash_size in
    ''|*[!0-9]*) fail memsizeinfo-values ;;
esac
printf 'marble_v7_storage_dm0=pass|name=%s|slave=%s|mainStorageDevice=sda|flashSize=%s\n' \
    "$name" "$slave" "$flash_size"
