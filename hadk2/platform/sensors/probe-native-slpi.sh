#!/bin/sh
set -eu

if [ "$#" -lt 1 ]; then
    printf 'usage: probe-native-slpi.sh EXPECTED_BOOT_ID [-- COMMAND [ARGS...]]\n' >&2
    exit 2
fi
boot_id=$1
shift
if [ "$#" -gt 0 ]; then
    [ "$1" = -- ] && [ "$#" -ge 2 ] || exit 2
    shift
fi

test "$(id -u)" = 0
test "$(cat /proc/sys/kernel/random/boot_id)" = "$boot_id"
grep -Fxq ID=sailfishos /etc/sailfish-release
bb=/usr/local/libexec/marble-netboot/busybox
bundle=$(CDPATH='' cd "$(dirname "$0")" && pwd)
test "$(cat "$bundle/kernel.release")" = "$(uname -r)"
(cd "$bundle" && sha256sum -c SHA256SUMS >/dev/null)

node=/sys/firmware/devicetree/base/soc/qcom,msm-ssc-sensors
test "$(tr -d '\000' < "$node/qcom,firmware-name")" = slpi2.mdt
slpi=
for dev in /sys/class/remoteproc/remoteproc*; do
    [ "$(cat "$dev/name")" = 2400000.remoteproc-slpi ] || continue
    slpi=$dev
    break
done
test -n "$slpi"

lock=/run/marble-slpi-probe.lock
mkdir -m 0700 "$lock"
started=
devdir=
added=$lock/firmware-added
boot=/sys/kernel/boot_slpi/boot
: > "$added"

cleanup()
{
    result=$?
    if [ -n "$started" ]; then
        printf '%s\n' 0 > "$boot" || result=1
        for _ in 1 2 3 4 5; do
            [ "$(cat "$slpi/state")" != offline ] || break
            sleep 1
        done
        slpi_state=$(cat "$slpi/state")
        printf 'marble_slpi_cleanup=%s\n' "$slpi_state"
        [ "$slpi_state" = offline ] || result=1
    fi
    if [ "$(cat "$slpi/state")" = offline ]; then
        while IFS= read -r name; do rm -f "/lib/firmware/$name"; done < "$added"
    fi
    if [ -n "$devdir" ]; then
        [ ! -c "$devdir/sensors" ] || "$bb" unlink "$devdir/sensors"
        rmdir "$devdir"
    fi
    rm -f "$added"
    rmdir "$lock"
    exit "$result"
}
trap cleanup EXIT
trap 'exit 1' INT TERM

test "$(cat "$slpi/state")" = offline
mkdir -p /lib/firmware
for file in "$bundle"/image/slpi2.* "$bundle"/image/slpir.jsn "$bundle"/image/slpius.jsn; do
    name=${file##*/}
    target=/lib/firmware/$name
    if [ -e "$target" ] || [ -L "$target" ]; then
        cmp "$file" "$target"
    else
        printf '%s\n' "$name" >> "$added"
        install -m 0644 "$file" "$target"
    fi
done

[ -d /sys/module/sensors_ssc ] || "$bb" insmod "$bundle/modules/sensors_ssc.ko"
test -w "$boot"
IFS=: read -r major minor < /sys/class/ssc/sensors/dev
devdir=$(mktemp -d /dev/marble-ssc.XXXXXX)
"$bb" mknod -m 0600 "$devdir/sensors" c "$major" "$minor"
"$bundle/probe-ssc-timer" "$devdir/sensors"

printf '%s\n' 1 > "$boot"
started=yes
for _ in 1 2 3 4 5 6 7 8 9 10 11 12; do
    [ "$(cat "$slpi/state")" != running ] || break
    sleep 1
done
test "$(cat "$slpi/firmware")" = slpi2.mdt
test "$(cat "$slpi/state")" = running

slpi_channels()
{
    found=1
    for path in /sys/bus/rpmsg/devices/2400000.remoteproc-slpi:glink-edge.*; do
        [ -e "$path" ] || continue
        printf '%s\n' "${path##*/}"
        found=0
    done
    return "$found"
}

for _ in 1 2 3 4 5; do
    if slpi_channels >/dev/null; then break; fi
    sleep 1
done
slpi_channels
printf 'marble_slpi=ready|fw=slpi2.mdt|state=running|rpmsg=present\n'

if [ "$#" -gt 0 ]; then "$@"; fi
