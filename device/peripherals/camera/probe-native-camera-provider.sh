#!/bin/sh
set -eu
hal=${MARBLE_HAL_ROOT:?use the verified slot-B HAL storage probe}
camera=/vendor/bin/hw/vendor.qti.camera.provider@2.7-service_64
allocator=/vendor/bin/hw/vendor.qti.hardware.display.allocator-service
if [ "${1:-}" = --vendor ] || [ "${1:-}" = --allocator ]; then
    android=$2
    nodes=$3
    fds=$4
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
    mount --bind "$fds/marble-hwbinder" "$android/dev/hwbinder"
    for name in binder vndbinder; do
        if [ -c "$fds/$name" ]; then mount --bind "$fds/$name" "$android/dev/$name"; fi
    done
    for path in "$nodes/"*; do
        [ -c "$path" ] || continue
        mount --bind "$path" "$android/dev/${path##*/}"
    done
    if [ -d /dev/dma_heap ]; then mount --bind /dev/dma_heap "$android/dev/dma_heap"; fi
    program=$camera
    if [ "$1" = --allocator ]; then program=$allocator; fi
    exec env \
        LD_LIBRARY_PATH=/vendor/lib64:/vendor/lib64/hw:/system/lib64/bootstrap:/system/lib64:/system_ext/lib64 \
        chroot "$android" \
        /system/bin/bootstrap/linker64 "$program"
fi

[ "$#" -eq 1 ] || { printf 'usage: %s EXPECTED_BOOT_ID\n' "$0" >&2; exit 2; }
[ "$(id -u)" -eq 0 ]
[ "$(cat /proc/sys/kernel/random/boot_id)" = "$1" ]
grep -Fxq ID=sailfishos /etc/sailfish-release
bundle=$(CDPATH='' cd "$(dirname "$0")" && pwd)
(cd "$bundle" && sha256sum -c SHA256SUMS >/dev/null)
. "$bundle/run-timeout.sh"
lock=/run/marble-camera-provider.lock
test -x "$hal$camera"
test -r /sys/class/video4linux/video0/name
mkdir -m 0700 "$lock"
scope=
nodes=
provider=
allocator_pid=
manager=
manager_vnd=
manager_system=
property_service=
mounted=
persist_mounted=

stop_child() {
    own_pid=$1
    [ -n "$own_pid" ] || return 0
    kill "$own_pid" 2>/dev/null || :
    sleep 0.3
    kill -KILL "$own_pid" 2>/dev/null || :
    wait "$own_pid" 2>/dev/null || :
}
cleanup() {
    stop_child "$provider"
    stop_child "$allocator_pid"
    stop_child "$manager_vnd"
    stop_child "$manager_system"
    stop_child "$manager"
    stop_child "$property_service"
    if [ -n "$scope" ]; then
        for name in registry allocator provider vndmanager systemmanager; do
            log=$scope/$name.log
            [ ! -r "$log" ] || tail -20 "$log"
        done
        if [ -n "$persist_mounted" ]; then umount "$scope/persist" || :; fi
        if [ -n "$mounted" ]; then umount "$fds" || :; fi
        if [ -r "$firmware_added" ]; then
            while IFS= read -r name; do rm -f "/lib/firmware/$name"; done < "$firmware_added"
        fi
        if [ -z "$persist_mounted$mounted" ] ||
                ! awk -v path="$scope/" 'index($5,path) == 1 { found=1 } END { exit !found }' /proc/self/mountinfo; then
            rm -rf "$scope"
        else
            printf 'marble_camera_cleanup=blocked|reason=mounts-remain\n' >&2
            return 1
        fi
    fi
    if [ -n "$nodes" ]; then
        for node in "$nodes/"*; do [ ! -e "$node" ] || unlink "$node"; done
        rmdir "$nodes"
    fi
    rmdir "$lock"
}
trap cleanup EXIT
trap 'exit 1' INT TERM
scope=$(mktemp -d /run/camera-hal.XXXXXX)
android=$scope/android
fds=$scope/binderfs
firmware_added=$scope/firmware-added
: > "$firmware_added"
nodes=$(mktemp -d /dev/camera-hal.XXXXXX)
mkdir -p "$fds" "$android/vendor" "$android/system" "$android/system_ext" "$android/proc" "$android/sys" \
    "$android/dev/dma_heap" "$android/dev/socket" "$android/data/vendor/camera" "$android/mnt/vendor/persist/camera"
for name in null random urandom hwbinder binder vndbinder; do : > "$android/dev/$name"; done
"$bundle/bin/camera-property-service" --seed "$android/dev/__properties__"
"$bundle/bin/camera-property-service" "$android/dev/__properties__" "$android/dev/socket/property_service" > "$scope/property.log" 2>&1 &
property_service=$!
for _ in 1 2 3 4 5; do
    [ ! -S "$android/dev/socket/property_service" ] || break
    sleep 0.2
done
test -S "$android/dev/socket/property_service"
kill -0 "$property_service"
for path in /sys/class/video4linux/* /sys/bus/media/devices/* /sys/class/kgsl/kgsl-3d0; do
    [ -r "$path/dev" ] || continue
    name=${path##*/}
    IFS=: read -r major minor < "$path/dev"
    mknod -m 0600 "$nodes/$name" c "$major" "$minor"
    : > "$android/dev/$name"
done
mount -t binder binder "$fds"
mounted=yes
"$bundle/bin/create-hwbinder" "$fds/binder-control"
chmod 0600 "$fds/marble-hwbinder"
loader=$bundle/lib/ld-linux-aarch64.so.1
"$loader" --library-path "$bundle/lib" "$bundle/bin/probe-camera-hidl-services" "$fds/marble-hwbinder" > "$scope/registry.log" 2>&1 &
manager=$!
for _ in 1 2 3 4; do
    kill -0 "$manager"
    if grep -Fxq marble_hwbinder_registry=ready "$scope/registry.log" 2>/dev/null; then break; fi
    sleep 1
done
grep -Fxq marble_hwbinder_registry=ready "$scope/registry.log"
for name in binder vndbinder; do
    test -c "$fds/$name"
    chmod 0600 "$fds/$name"
done
"$loader" --library-path "$bundle/lib" "$bundle/bin/marble-camera-aidl-registry" "$fds/vndbinder" > "$scope/vndmanager.log" 2>&1 &
manager_vnd=$!
"$loader" --library-path "$bundle/lib" "$bundle/bin/marble-camera-aidl-registry" "$fds/binder" > "$scope/systemmanager.log" 2>&1 &
manager_system=$!
sleep 1
kill -0 "$manager_vnd"
kill -0 "$manager_system"
printf 'marble_camera_aidl_managers=active\n'
test "$(tr -d '\000' < /sys/firmware/devicetree/base/soc/qcom,lx7/fw_name)" = CAMERA_ICP
firmware_dir="$hal/vendor/firmware"
test -s "$firmware_dir/CAMERA_ICP.mdt"
mkdir -p /lib/firmware
for firmware in "$firmware_dir/CAMERA_ICP.mdt" "$firmware_dir"/CAMERA_ICP.b[0-9][0-9]; do
    name=${firmware##*/}
    target=/lib/firmware/$name
    if [ -e "$target" ] || [ -L "$target" ]; then
        cmp "$firmware" "$target"
    else
        printf '%s\n' "$name" >> "$firmware_added"
        install -m 0644 "$firmware" "$target"
    fi
done
grep -Fqx PARTNAME=persist /sys/class/block/sdf7/uevent
IFS=: read -r major minor < /sys/class/block/sdf7/dev
mknod -m 0600 "$nodes/persist" b "$major" "$minor"
mkdir "$scope/persist"
mount -t ext4 -o ro,noload,nosuid,nodev,noexec "$nodes/persist" "$scope/persist"
persist_mounted=yes
firmware_count=0
for file in "$scope/persist/camera/"*.bin; do
    [ -f "$file" ] && [ ! -L "$file" ] || continue
    name=${file##*/}
    case "$name" in *dcal*|*oiscal*|*afc*|*dual*cal*|*sensor*cal*) ;; *) continue ;; esac
    install -m 0600 "$file" "$android/mnt/vendor/persist/camera/$name"
    firmware_count=$((firmware_count + 1))
done
printf 'marble_camera_calibration_files=%s|source=persist-readonly\n' "$firmware_count"
umount "$scope/persist"
persist_mounted=
printf 'marble_camera_icp_firmware=staged|files=%s\n'  "$(wc -l < "$firmware_added" | tr -d '[:space:]')"
unshare -m /bin/sh "$0" --allocator "$android" "$nodes" "$fds" > "$scope/allocator.log" 2>&1 &
allocator_pid=$!
for _ in 1 2 3 4 5; do
    kill -0 "$allocator_pid"
    if grep -q '^marble_hwbinder_allocator=registered' "$scope/registry.log"; then break; fi
    sleep 1
done
grep -q '^marble_hwbinder_allocator=registered' "$scope/registry.log"
unshare -m /bin/sh "$0" --vendor "$android" "$nodes" "$fds" > "$scope/provider.log" 2>&1 &
provider=$!
for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24; do
    kill -0 "$provider"
    if grep -q '^marble_hwbinder_provider=registered' "$scope/registry.log"; then break; fi
    sleep 1
done
grep -q '^marble_hwbinder_provider=registered' "$scope/registry.log"
rc=0
run_timeout 18 "$loader" --library-path "$bundle/lib" "$bundle/bin/probe-camera-provider" \
    "$fds/marble-hwbinder" > "$scope/ids.log" || rc=$?
cat "$scope/ids.log"
test "$rc" -eq 0
grep -Fxq 'marble_camera_ids=ready|count=7' "$scope/ids.log"
for index in 0 1 2 3; do
    grep -F "marble_camera_property=updated|name=persist.vendor.camera.modulename$index.info|" "$scope/property.log"
done
