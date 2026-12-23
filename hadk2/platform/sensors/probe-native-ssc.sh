#!/bin/sh
set -eu

bb=/usr/local/libexec/marble-netboot/busybox
hal=${MARBLE_HAL_ROOT:?use the verified slot-B HAL storage probe}
registry_seed=${MARBLE_SSC_PERSIST_REGISTRY:-0}
case "$registry_seed" in 0|1) ;; *) exit 2;; esac

if [ "${1:-}" = --seed-registry ]; then
    seed=$2/registry-seed
    dest=$2/mnt/vendor/persist/sensors/registry
    mount --make-rprivate /
    mkdir -m 0700 "$seed"
    mount -t ext4 -o ro,noload,nosuid,nodev,noexec "$3/persist" "$seed"
    source=$seed/sensors/registry
    test -d "$source/registry"
    test ! -L "$seed/sensors"
    test ! -L "$source"
    unexpected=$(find "$source" ! -type f ! -type d -print)
    test -z "$unexpected"
    count=$(find "$source/registry" -type f | wc -l | tr -d '[:space:]')
    test "$count" -gt 0
    (umask 077; cp -R "$source/." "$dest/")
    umount "$seed"
    rmdir "$seed"
    printf 'marble_ssc_registry_seed=ready|source=persist-read-only|files=%s\n' "$count"
    exit
fi

if [ "${1:-}" = --vendor ]; then
    android=$2
    nodes=$3
    system=$hal/system/system
    [ -d "$system/lib64" ] || system=$hal/system
    mount --make-rprivate /
    mount --bind "$hal/vendor" "$android/vendor"
    mount --bind "$hal/system_ext" "$android/system_ext"
    mount --bind "$system" "$android/system"
    mount -t proc -o ro,nosuid,nodev,noexec proc "$android/proc"
    mount --bind /sys "$android/sys"
    mount -o remount,bind,ro "$android/sys"
    for name in null random urandom; do mount --bind "/dev/$name" "$android/dev/$name"; done
    for name in adsprpc-smd adsprpc-smd-secure; do mount --bind "$nodes/$name" "$android/dev/$name"; done
    if [ -d /dev/dma_heap ]; then mount --bind /dev/dma_heap "$android/dev/dma_heap"; fi
    exec chroot "$android" /busybox env \
        LD_LIBRARY_PATH=/vendor/lib64:/system/lib64/bootstrap:/system/lib64:/system_ext/lib64 \
        ADSP_LIBRARY_PATH='/vendor/lib/rfsa/adsp;/vendor/dsp;/vendor/dsp/ssc' \
        /system/bin/bootstrap/linker64 /vendor/bin/sscrpcd sensorspd
fi

case "$#:${1:-}" in
    0:) mode=samples ;;
    1:orientation) mode=orientation ;;
    1:orientation-system) mode=orientation-system ;;
    1:serve) mode=serve ;;
    1:--) printf 'usage: probe-native-ssc.sh [orientation | orientation-system | serve | -- COMMAND [ARG ...]]\n' >&2; exit 2 ;;
    *:--) mode='command'; shift ;;
    *) printf 'usage: probe-native-ssc.sh [orientation | orientation-system | serve | -- COMMAND [ARG ...]]\n' >&2; exit 2 ;;
esac
test "$(id -u)" = 0
grep -Fxq ID=sailfishos /etc/sailfish-release
test -d /run/marble-slpi-probe.lock
bundle=$(CDPATH='' cd "$(dirname "$0")" && pwd)
test "$(cat "$bundle/kernel.release")" = "$(uname -r)"
(cd "$bundle" && sha256sum -c SHA256SUMS >/dev/null)
test -x "$hal/vendor/bin/sscrpcd"
test -r "$hal/vendor/etc/sensors/sns_reg_config"

if pgrep -x pd-mapper >/dev/null || pgrep -x sscrpcd >/dev/null; then
    printf 'marble_ssc=blocked|reason=already-running\n' >&2
    exit 1
fi

scope=$(mktemp -d /run/ssc-probe.XXXXXX)
nodes=
daemon=
mapper_pid=
android=$scope/android

stop_child()
{
    pid=$1
    [ -n "$pid" ] || return 0
    kill "$pid" 2>/dev/null || :
    for _ in 1 2 3; do
        kill -0 "$pid" 2>/dev/null || break
        sleep 0.3
    done
    kill -KILL "$pid" 2>/dev/null || :
    wait "$pid" 2>/dev/null || :
}

cleanup()
{
    stop_child "$daemon"
    stop_child "$mapper_pid"
    for name in sscrpcd mapper; do
        log=$scope/$name.log
        [ ! -r "$log" ] || tail -20 "$log"
    done
    if [ -n "$nodes" ]; then
        for name in adsprpc-smd adsprpc-smd-secure persist; do
            [ ! -e "$nodes/$name" ] || "$bb" unlink "$nodes/$name"
        done
        rmdir "$nodes"
    fi
    rm -rf "$scope"
}
trap cleanup EXIT
trap 'exit 1' INT TERM

while IFS= read -r module; do
    name=$(printf '%s' "${module%.ko}" | tr '-' '_')
    [ -d "/sys/module/$name" ] || "$bb" insmod "$bundle/kernel/modules/$module"
done < "$bundle/kernel/modules.load"

nodes=$(mktemp -d /dev/ssc-probe.XXXXXX)
mkdir -p "$android/vendor" "$android/system" "$android/system_ext" "$android/proc" "$android/sys" \
    "$android/dev/dma_heap" "$android/tmp" "$android/data/vendor/sensors" \
    "$android/mnt/vendor/persist/sensors/registry/registry"
for name in null random urandom adsprpc-smd adsprpc-smd-secure; do : > "$android/dev/$name"; done
for name in adsprpc-smd adsprpc-smd-secure; do
    IFS=: read -r major minor < "/sys/class/fastrpc/$name/dev"
    "$bb" mknod -m 0600 "$nodes/$name" c "$major" "$minor"
done
if [ "$registry_seed" -eq 1 ]; then
    grep -Fqx PARTNAME=persist /sys/class/block/sdf7/uevent
    IFS=: read -r major minor < /sys/class/block/sdf7/dev
    "$bb" mknod -m 0600 "$nodes/persist" b "$major" "$minor"
    "$bb" unshare -m "$0" --seed-registry "$android" "$nodes"
fi
install -m 0700 "$bb" "$android/busybox"

loader=$bundle/lib/ld-linux-aarch64.so.1
"$loader" --library-path "$bundle/mapper/lib:$bundle/lib" "$bundle/mapper/bin/pd-mapper" > "$scope/mapper.log" 2>&1 &
mapper_pid=$!
sleep 2
kill -0 "$mapper_pid"
"$bb" unshare -m "$0" --vendor "$android" "$nodes" > "$scope/sscrpcd.log" 2>&1 &
daemon=$!
sleep 1
kill -0 "$daemon"

case "$mode" in
    orientation) "$bundle/probe-sensorfw-orientation.sh" "$scope"; exit ;;
    orientation-system) "$bundle/probe-sensorfw-orientation.sh" "$scope" system; exit ;;
    serve) "$bundle/probe-sensorfw-orientation.sh" "$scope" serve; exit ;;
esac

if [ "$mode" = command ]; then
    "$bb" timeout -s KILL 12 "$loader" --library-path "$bundle/lib" "$bundle/ssccli" \
        --sensor accelerometer --timeout 1 > "$scope/preflight.log" 2>&1 || {
        tail -12 "$scope/preflight.log" >&2
        exit 1
    }
    grep -q '^Accelerometer sensor measurement:' "$scope/preflight.log"
    printf 'marble_ssc=ready|mode=command-preflight\n'
    "$@"
    exit
fi

failed=0
for entry in 'accelerometer:Accelerometer:10' 'light:Light:1' 'proximity:Proximity:1' \
    'gyroscope:Gyroscope:10' 'magnetometer:Magnetometer:5' 'compass:Compass:5'; do
    name=${entry%%:*}
    label_and_min=${entry#*:}
    label=${label_and_min%%:*}
    minimum=${label_and_min#*:}
    log=$scope/$name.log
    result=0
    "$bb" timeout -s KILL 16 "$loader" --library-path "$bundle/lib" "$bundle/ssccli" \
        --sensor "$name" --timeout 4 > "$log" 2>&1 || result=$?
    count=$(grep -c "^$label sensor measurement:" "$log" || :)
    printf 'marble_sensor_samples=%s|count=%s|exit=%s\n' "$name" "$count" "$result"
    if [ "$result" -ne 0 ] || [ "$count" -lt "$minimum" ]; then
        tail -12 "$log"
        failed=1
    fi
done
test "$failed" -eq 0
printf 'marble_ssc=ready|mode=physical-sensor-samples\n'
