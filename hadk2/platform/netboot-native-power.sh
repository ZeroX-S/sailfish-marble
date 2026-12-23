#!/bin/sh
set -eu

bb=/usr/local/libexec/marble-netboot/busybox
modules=/marble-native-power
cd "$modules"
test "$(cat kernel.release)" = "$(uname -r)"
"$bb" sha256sum -c SHA256SUMS

load_module()
{
    name=$1
    shift
    kernel_name=$(printf '%s' "$name" | tr '-' '_')
    if [ ! -d "/sys/module/$kernel_name" ]; then
        "$bb" insmod "./$name.ko" "$@"
    fi
}

load_module reboot-mode
load_module qcom-pon
load_module mtd
# The PON driver references mtdoops for bark events. Marble uses UFS and
# does not have an MTD partition for crash logs.
test -r /proc/mtd
if grep -Eq '^mtd[0-9]+:' /proc/mtd; then
    printf '%s\n' 'marble_power_modules=blocked|reason=unexpected-mtd' >&2
    exit 1
fi
load_module mtdoops mtddev=marble-unassigned
load_module pm8941-pwrkey
load_module rtc-pm8xxx
make_node()
{
    sysfs=$1
    path=$2
    IFS=: read -r major minor < "$sysfs/dev"
    [ -c "$path" ] || "$bb" mknod -m 0600 "$path" c "$major" "$minor"
}

power_key=
for event in /sys/class/input/event*/device/name; do
    [ -r "$event" ] || continue
    IFS= read -r name < "$event"
    case "$name" in
        pmic_pwrkey|pmic_resin)
            input=${event%/device/name}
            node=${input##*/}
            make_node "$input" "/dev/input/$node"
            if [ "$name" = pmic_pwrkey ]; then power_key=$node; fi
            ;;
    esac
done
test -n "$power_key"
test -r /sys/class/rtc/rtc0/wakealarm
make_node /sys/class/rtc/rtc0 /dev/rtc0
printf 'marble_power_modules=ready|key=%s|rtc=rtc0\n' "$power_key"
