#!/bin/sh
set -eu

bb=/usr/local/libexec/marble-netboot/busybox

if [ "${1:-}" = --vendor ]; then
    android=$2
    nodes=$3
    hwbinder=$4
    hal=$5
    system=$6
    mount --make-rprivate /
    mount -t proc -o ro,nosuid,nodev,noexec proc "$android/proc"
    mount --bind "$hal/vendor" "$android/vendor"
    mount --bind "$hal/system_ext" "$android/system_ext"
    mount --bind "$system" "$android/system"
    mount -t vfat -o ro,nosuid,nodev,noexec "$nodes/firmware" "$android/vendor/bt_firmware"
    for name in null random urandom; do
        mount --bind "/dev/$name" "$android/dev/$name"
    done
    for name in btpower ttyHS0; do
        mount --bind "$nodes/$name" "$android/dev/$name"
    done
    mount --bind "$hwbinder" "$android/dev/hwbinder"
    exec chroot "$android" /busybox env \
        LD_LIBRARY_PATH=/vendor/lib64:/system/lib64/bootstrap:/system/lib64:/system_ext/lib64 \
        /system/bin/bootstrap/linker64 /vendor/bin/hw/android.hardware.bluetooth@1.0-service-qti
fi

if [ "${1:-}" = --bluezd ]; then
    mount --make-rprivate /
    mount --bind "$2" /var/lib/bluetooth
    exec /usr/libexec/bluetooth/bluetoothd --nodetach --configfile="$3"
fi

case "$#:${1:-}" in
    1:hci|1:bluez) mode=$1 ;;
    *) printf 'usage: probe-native-bluetooth.sh hci|bluez\n' >&2; exit 2 ;;
esac

hal=${MARBLE_HAL_ROOT:?use netboot-native-hal-storage.sh --system-ext -- to launch the probe}
bundle=$(CDPATH='' cd "$(dirname "$0")" && pwd)
test "$(id -u)" = 0
grep -Fxq ID=sailfishos /etc/sailfish-release
test "$(cat "$bundle/kernel.release")" = "$(uname -r)"
(cd "$bundle" && sha256sum -c SHA256SUMS >/dev/null)
grep -Fqx PARTNAME=bluetooth_b /sys/class/block/sde36/uevent
grep -Eq '^androidboot\.slot_suffix[[:space:]]*=[[:space:]]*"_b"[[:space:]]*$' /proc/bootconfig
system=$hal/system/system
[ -d "$system/lib64" ] || system=$hal/system
test -x "$system/bin/bootstrap/linker64"
test -x "$hal/system_ext/bin/hwservicemanager"
test -x "$hal/vendor/bin/hw/android.hardware.bluetooth@1.0-service-qti"
test -e "$hal/vendor/lib64/hw/android.hardware.bluetooth@1.0-impl-qti.so"
test -d "$hal/vendor/bt_firmware"

if [ "$mode" = bluez ]; then
    ! systemctl is-active --quiet bluetooth.service
    if busctl --system --acquired --no-pager list | grep -q '^org.bluez[[:space:]]'; then exit 1; fi
    if ls /sys/class/bluetooth/hci* >/dev/null 2>&1; then exit 1; fi
fi

scope=$(mktemp -d /run/marble-bt.XXXXXX)
nodes=
android=$scope/android
binderfs=$scope/binderfs
hwbinder=$binderfs/marble-hwbinder
manager=
vendor_pid=
bluebinder=
bluezd=
bus_pid=
binder_mounted=
vhci_created=
rfkill_id=
rfkill_before=

stop_child()
{
    pid=$1
    [ -n "$pid" ] || return 0
    if kill -0 "$pid" 2>/dev/null; then
        kill "$pid" 2>/dev/null || :
        for _ in 1 2 3; do
            kill -0 "$pid" 2>/dev/null || break
            sleep 0.3
        done
        kill -KILL "$pid" 2>/dev/null || :
    fi
    wait "$pid" 2>/dev/null || :
}

cleanup()
{
    stop_child "$bluezd"
    if [ -n "$rfkill_id" ] && [ "$rfkill_before" = 1 ]; then
        rfkill block "$rfkill_id" || :
    fi
    stop_child "$bus_pid"
    stop_child "$bluebinder"
    stop_child "$vendor_pid"
    stop_child "$manager"
    for name in registry vendor bluebinder bluezd bus; do
        log=$scope/$name.log
        [ ! -f "$log" ] || sed -E 's/([[:xdigit:]]{2}:){5}[[:xdigit:]]{2}/<address>/g' "$log"
    done
    if [ -n "$vhci_created" ]; then "$bb" unlink /dev/vhci; fi
    if [ -n "$nodes" ]; then
        for name in btpower ttyHS0 firmware; do
            [ ! -e "$nodes/$name" ] || "$bb" unlink "$nodes/$name"
        done
        rmdir "$nodes"
    fi
    if [ -n "$binder_mounted" ]; then umount "$binderfs" || return 1; fi
    rm -rf "$scope"
}
trap cleanup EXIT
trap 'exit 1' INT TERM

for module in btpower hci_vhci bnep; do
    if [ "$module" != btpower ] && [ "$mode" = hci ]; then continue; fi
    [ -d "/sys/module/$module" ] || "$bb" insmod "$bundle/modules/$module.ko"
done

nodes=$(mktemp -d /dev/marble-bt.XXXXXX)
for name in btpower ttyHS0 firmware; do
    case "$name" in
        btpower) sys=/sys/class/bt-dev/btpower/dev; kind=c ;;
        ttyHS0) sys=/sys/class/tty/ttyHS0/dev; kind=c ;;
        firmware) sys=/sys/class/block/sde36/dev; kind=b ;;
    esac
    IFS=: read -r major minor < "$sys"
    "$bb" mknod -m 0600 "$nodes/$name" "$kind" "$major" "$minor"
done
firmware=fc94ac4028313cccc6bd1789955416ca3a63e9fce6d5f23d0f271aa8ad04ac7e
printf '%s  %s\n' "$firmware" "$nodes/firmware" | sha256sum -c

mkdir -p "$binderfs" "$android/dev/socket" "$android/proc" "$android/system" \
    "$android/system_ext" "$android/vendor" "$android/data/vendor/bluetooth"
mount -t binder binder "$binderfs"
binder_mounted=yes
"$bundle/bin/create-hwbinder" "$binderfs/binder-control"
chmod 0600 "$hwbinder"
for name in null random urandom btpower ttyHS0 hwbinder; do : > "$android/dev/$name"; done
install -m 0444 "$bundle/hal.properties" "$android/dev/__properties__"
install -m 0700 "$bb" "$android/busybox"

: > "$scope/registry.log"
"$bundle/lib/ld-linux-aarch64.so.1" --library-path "$bundle/lib" "$bundle/bin/marble-bt-registry" \
    "$hwbinder" > "$scope/registry.log" 2>&1 &
manager=$!
for _ in 1 2 3 4; do
    kill -0 "$manager"
    if grep -Fxq marble_hwbinder_registry=ready "$scope/registry.log"; then break; fi
    sleep 1
done
grep -Fxq marble_hwbinder_registry=ready "$scope/registry.log"

"$bb" unshare -m "$0" --vendor "$android" "$nodes" "$hwbinder" "$hal" "$system" > "$scope/vendor.log" 2>&1 &
vendor_pid=$!
for _ in 1 2 3 4 5; do
    kill -0 "$vendor_pid"
    if grep -q '^marble_hwbinder_hci=registered' "$scope/registry.log"; then break; fi
    sleep 1
done
grep -q '^marble_hwbinder_hci=registered' "$scope/registry.log"

if [ "$mode" = hci ]; then
    "$bb" timeout -s KILL 20 "$bundle/lib/ld-linux-aarch64.so.1" --library-path "$bundle/lib" \
        "$bundle/bin/probe-marble-hci" "$hwbinder"
    exit
fi

if [ ! -c /dev/vhci ]; then
    IFS=: read -r major minor < /sys/class/misc/vhci/dev
    "$bb" mknod -m 0600 /dev/vhci c "$major" "$minor"
    vhci_created=yes
fi
test -c /dev/rfkill
: > "$scope/bluebinder.log"
"$bundle/lib/ld-linux-aarch64.so.1" --library-path "$bundle/lib" "$bundle/bin/bluebinder" \
    --hidl-device "$hwbinder" > "$scope/bluebinder.log" 2>&1 &
bluebinder=$!
for _ in 1 2 3 4 5 6 7 8; do
    kill -0 "$bluebinder"
    if grep -Fq 'Bluetooth binder initialized successfully' "$scope/bluebinder.log"; then break; fi
    sleep 1
done
grep -Fq 'Bluetooth binder initialized successfully' "$scope/bluebinder.log"
set -- /sys/class/bluetooth/hci*
test "$#" -eq 1 && test -d "$1"
controller=${1##*/}
printf 'marble_native_vhci=%s\n' "$controller"

for rf in /sys/class/rfkill/rfkill*; do
    [ "$(cat "$rf/name")" = "$controller" ] || continue
    test "$(cat "$rf/type")" = bluetooth
    test "$(cat "$rf/hard")" = 0
    rfkill_id=${rf##*/rfkill}
    rfkill_before=$(cat "$rf/soft")
    break
done
test -n "$rfkill_id"
rfkill unblock "$rfkill_id"
test "$(cat "/sys/class/rfkill/rfkill$rfkill_id/soft")" = 0

export DBUS_SYSTEM_BUS_ADDRESS="unix:path=$scope/bus"
cat > "$scope/bus.conf" <<CONFIG
<busconfig>
  <type>system</type>
  <listen>$DBUS_SYSTEM_BUS_ADDRESS</listen>
  <auth>EXTERNAL</auth>
  <policy user="root">
    <allow own="org.bluez"/>
    <allow send_destination="*"/>
    <allow receive_sender="*"/>
  </policy>
</busconfig>
CONFIG
dbus-daemon --nofork --config-file="$scope/bus.conf" > "$scope/bus.log" 2>&1 &
bus_pid=$!
for _ in 1 2 3 4; do [ ! -S "$scope/bus" ] || break; sleep 1; done
test -S "$scope/bus"

cat > "$scope/bluez.conf" <<'CONFIG'
[General]
ControllerMode = dual
[Policy]
AutoEnable = false
CONFIG
mkdir -p /var/lib/bluetooth "$scope/bluez-state"
"$bb" unshare -m "$0" --bluezd "$scope/bluez-state" "$scope/bluez.conf" > "$scope/bluezd.log" 2>&1 &
bluezd=$!
for _ in 1 2 3 4 5 6; do
    kill -0 "$bluezd"
    if busctl --address="$DBUS_SYSTEM_BUS_ADDRESS" --no-pager list | grep -q '^org.bluez[[:space:]]'; then break; fi
    sleep 1
done
busctl --address="$DBUS_SYSTEM_BUS_ADDRESS" --no-pager list | grep '^org.bluez[[:space:]]'
"$bb" timeout -s KILL 26 "$bundle/lib/ld-linux-aarch64.so.1" --library-path "$bundle/lib" \
    "$bundle/bin/probe-bluez-discovery" "/org/bluez/$controller"
