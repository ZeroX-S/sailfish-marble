#!/bin/sh
set -eu

check=${1:?HVF audit directory required}

fail() {
    printf 'marble_v9_storage=fail|%s\n' "$1" >&2
    exit 1
}

dm=/sys/class/block/dm-0
name=marble-fingerprint-ssd
slave=sda2
[ -r "$dm/dm/name" ] && [ "$(cat "$dm/dm/name")" = "$name" ] || fail dm-0-name
[ "$(cat "$dm/dm/uuid")" = MARBLE-FINGERPRINT-SSD-V2 ] || fail dm-0-uuid
[ -e "$dm/slaves/$slave" ] || fail dm-0-slave
grep -qx 'PARTNAME=ssd' "$dm/slaves/$slave/uevent" || fail dm-0-partname
set -- "$dm"/slaves/loop[0-9]*
[ "$#" -eq 1 ] && grep -Fxq '/var/lib/marble-fingerprint/ssd-view/cow' "$1/loop/backing_file" || fail dm-0-cow
[ "$(cat /sys/class/block/dm-1/dm/name)" = marble-hal-standalone-verified ] || fail dm-1-name

root_devnum=$(findmnt -nr -M / -o MAJ:MIN)
home_devnum=$(findmnt -nr -M /home -o MAJ:MIN)
[ -n "$root_devnum" ] && [ "$root_devnum" = "$home_devnum" ] || fail root-home-device
device=$(sed -n 's/^DEVNAME=//p' "/sys/dev/block/$root_devnum/uevent")
[ -b "/dev/$device" ] || fail userdata-device

probe_qml() {
    /usr/local/libexec/marble-busybox timeout 25 env \
        QT_QPA_PLATFORM=minimal QT_QPA_GENERIC_PLUGINS= QT_QUICK_BACKEND=software \
        QT_LOGGING_TO_CONSOLE=1 QT_LOGGING_RULES='qml.debug=true;*.warning=true' \
        "$check/verify-storage-qml" "/usr/share/translations/settings-system-$1.qm" \
        "$check/verify-storage-dm0.qml" 2>&1
}

if probe=$(probe_qml en_US); then
    printf '%s\n' "$probe"
else
    printf '%s\n' "$probe" >&2
    fail storage-qml-probe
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

# UDisks must expose the real block and both mountpoints, with no automount.
service=org.freedesktop.UDisks2
block=/org/freedesktop/UDisks2/block_devices/$device
[ "$(busctl --system --timeout=5s get-property "$service" "$block" "$service.Block" IdLabel)" = 's "sailfish-root"' ] ||
    fail udisks-root-label
[ "$(busctl --system --timeout=5s get-property "$service" "$block" "$service.Block" HintAuto)" = 'b false' ] ||
    fail udisks-automount
[ "$(busctl --system --timeout=5s get-property "$service" "$block" "$service.Block" HintSystem)" = 'b true' ] ||
    fail udisks-system
mounts=$(gdbus call --system --timeout 5 --dest "$service" --object-path "$block" \
    --method org.freedesktop.DBus.Properties.Get "$service.Filesystem" MountPoints)
printf '%s\n' "$mounts" | grep -Fq "b'/'" || fail udisks-root-mount
printf '%s\n' "$mounts" | grep -Fq "b'/home'" || fail udisks-home-mount
printf 'marble_v9_storage_udisks=pass|device=%s|label=sailfish-root|mounts=/,/home|automount=false\n' "$device"

mount_table=$(awk '$2 == "/" || $2 == "/home" {print $1, $2, $3}' /etc/mtab)
[ "$mount_table" = "$(printf 'dev/%s / ext4\n/dev/%s /home ext4' "$device" "$device")" ] ||
    fail kernel-mount-sources

rows=$(printf '%s\n' "$probe" | sed -n 's/^qml: partition_model=//p')
actual=$(LC_ALL=C df -Pk / | awk 'NR == 2 {print $2, $4}')
awk -v rows="$rows" -v actual="$actual" '
    BEGIN {
        if (split(rows, model, ",") != 5 || split(actual, df, " ") != 2) exit 1
        for (i = 1; i <= 5; i++) if (model[i] !~ /^[0-9]+$/) exit 1
        if (df[1] !~ /^[1-9][0-9]*$/ || df[2] !~ /^[1-9][0-9]*$/) exit 1
        total = model[4] + model[5]
        if (model[1] != 0 || model[2] != 1 || model[3] != 0 || model[4] != 0 ||
            total <= 0 || total < df[2] * .95 || total > df[2] * 1.05 || total > df[1]) exit 1
        printf "marble_v9_partition_free=pass|system_kib=%s|user_kib=%s|sum_kib=%.0f|actual_root_free_kib=%s|actual_root_size_kib=%s\n",
               model[4], model[5], total, df[2], df[1]
    }' || fail partition-count-or-free-kib
printf '%s\n' "$probe" | grep -Fxq 'qml: stock_storage_qml=pass' || fail stock-storage-pages

if zh_probe=$(probe_qml zh_CN); then
    printf '%s\n' "$zh_probe" | grep -Fxq 'qml: stock_storage_qml=pass' || fail stock-storage-pages-zh-CN
else
    printf '%s\n' "$zh_probe" >&2
    fail storage-qml-probe-zh-CN
fi
printf '%s\n' "$probe" | sed -n 's/^qml: about_storage_display=/about_storage_display=/p'
printf '%s\n' "$zh_probe" | sed -n 's/^qml: about_storage_display=/about_storage_display_zh_CN=/p'
printf '%s\n' "$probe" | sed -n 's/^qml: settings_storage_available=/settings_storage_available=/p'
echo 'marble_v9_stock_storage_pages=pass|About=stock-MemInfoItem-en_US,zh_CN|Storage=stock-available-label'
