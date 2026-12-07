#!/bin/sh
set -eu
export ANDROID_I18N_ROOT=/system
hal=${MARBLE_HAL_ROOT:?use the verified Marble HAL mounts}
camera=/vendor/bin/hw/vendor.qti.camera.provider@2.7-service_64
allocator=/vendor/bin/hw/vendor.qti.hardware.display.allocator-service
if [ "${1:-}" = --vendor ] || [ "${1:-}" = --allocator ] || [ "${1:-}" = --capture ]; then
    android=$2
    nodes=$3
    fds=$4
    system=$hal/system/system
    [ -d "$system/lib64" ] || system=$hal/system
    mount --make-rprivate /
    mount --bind "$hal/vendor" "$android/vendor"
    if [ -r "$hal/vendor/etc/camera/camxoverridesettings.txt" ]; then
        mount --bind "$android/camxoverridesettings.txt" "$android/vendor/etc/camera/camxoverridesettings.txt"
    fi
    mount --bind "$hal/system_ext" "$android/system_ext"
    # The standalone EROFS omits Android's root aliases. Keep its real
    # payload read-only and provide /system/vendor and /system/system_ext
    # in the private chroot (CamX searches /system/vendor for DSP libraries).
    for dir in bin etc lib64; do
        mount --bind "$system/$dir" "$android/system/$dir"
    done
    if [ -f "$system/build.prop" ]; then
        mount --bind "$system/build.prop" "$android/system/build.prop"
    fi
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
    # Morpho needs framework Stagefright. Keep vendor Binder for the camera service manager.
    library=libstagefright_foundation.so
    if [ "$1" != --allocator ] && [ -f "$android/system/lib64/$library" ] &&
            [ -f "$android/vendor/lib64/$library" ]; then
        mount --bind "$android/system/lib64/$library" "$android/vendor/lib64/$library"
    fi
    if [ "$1" = --capture ]; then
        capture_id=$5
        capture_mode=$6
        unset MARBLE_CAMERA_CONFIGURE_ONLY MARBLE_CAMERA_DAEMON
        set -- MARBLE_CAMERA_FRAME_ID="$capture_id" \
            LD_LIBRARY_PATH=/vendor/lib64:/vendor/lib64/hw:/system/lib64/bootstrap:/system/lib64:/system_ext/lib64 \
            chroot "$android" /system/bin/bootstrap/linker64 /camera-frame-probe
        if [ "$capture_mode" = configure ]; then set -- MARBLE_CAMERA_CONFIGURE_ONLY=1 "$@"; fi
        if [ "$capture_mode" = daemon ]; then set -- MARBLE_CAMERA_DAEMON=1 "$@"; fi
        exec env "$@"
    fi
    program=$camera
    if [ "$1" = --allocator ]; then program=$allocator; fi
    exec env \
        LD_LIBRARY_PATH=/vendor/lib64:/vendor/lib64/hw:/system/lib64/bootstrap:/system/lib64:/system_ext/lib64 \
        chroot "$android" \
        /system/bin/bootstrap/linker64 "$program"
fi

[ "$#" -ge 1 ] && [ "$#" -le 3 ] || { printf 'usage: %s EXPECTED_BOOT_ID [configure|capture|daemon] [0|1]\n' "$0" >&2; exit 2; }
mode=${2:-configure}
camera_id=${3:-0}
case "$mode:$camera_id" in configure:[01]|capture:[01]|daemon:0) ;; *) exit 2;; esac
[ "$(id -u)" -eq 0 ]
[ "$(cat /proc/sys/kernel/random/boot_id)" = "$1" ]
grep -Fxq ID=sailfishos /etc/sailfish-release
bundle=$(CDPATH='' cd "$(dirname "$0")" && pwd)
(cd "$bundle" && sha256sum -c SHA256SUMS >/dev/null)
runtime=$bundle
if [ -d "$bundle/runtime" ]; then
    runtime=$bundle/runtime
elif [ -f "$bundle/viewfinder.release" ]; then
    runtime=/usr/libexec/marble-camera-suspend-v1/camera
fi
(cd "$runtime" && sha256sum -c SHA256SUMS >/dev/null)
. "$runtime/run-timeout.sh"
if [ "$mode" != configure ] && [ -f "$bundle/viewfinder.release" ]; then
    "$bundle/check-capture.sh" "$1"
    if [ "$mode" = capture ]; then test -n "${MARBLE_CAMERA_TRACE_DIR:-}"; fi
fi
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
log_receiver=
log_filter=
mounted=
persist_mounted=

stop_child() {
    own_pid=$1
    [ -n "$own_pid" ] || return 0
    kill "$own_pid" 2>/dev/null || :
    sleep 1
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
    stop_child "$log_receiver"
    stop_child "$log_filter"
    if [ -n "$scope" ]; then
        for name in registry allocator provider vndmanager systemmanager; do
            log=$scope/$name.log
            [ ! -r "$log" ] || tail -20 "$log"
        done
        if [ -r "$scope/logdw.log" ]; then
            grep -iE 'CAMX|CHIUSECASE|Gralloc|CamxHAL' "$scope/logdw.log" | \
                grep -ivE 'serial|fuseid|module.*info|otp' | tail -220 || :
        fi
        if [ -n "${MARBLE_CAMERA_TRACE_DIR:-}" ]; then
            for trace in "$scope"/trace.*; do
                [ ! -f "$trace" ] || cp "$trace" "$MARBLE_CAMERA_TRACE_DIR/"
            done
        fi
        if [ -n "$persist_mounted" ]; then umount "$scope/persist" || :; fi
        if [ -n "$mounted" ]; then umount "$fds" || :; fi
        if [ -n "${firmware_added:-}" ] && [ -r "$firmware_added" ]; then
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
trap cleanup 0
trap 'exit 1' HUP INT TERM
if [ "$mode" = capture ]; then rm -f "/run/marble-camera-frame-$camera_id.ready"; fi
scope=$(mktemp -d /run/camera-hal.XXXXXX)
android=$scope/android
fds=$scope/binderfs
firmware_added=$scope/firmware-added
: > "$firmware_added"
nodes=$(mktemp -d /dev/camera-hal.XXXXXX)
mkdir -p "$fds" "$android/vendor" "$android/system/bin" "$android/system/etc" \
    "$android/system/lib64" "$android/system_ext" "$android/proc" "$android/sys" \
    "$android/dev/dma_heap" "$android/dev/socket" "$android/data/vendor/camera" "$android/mnt/vendor/persist/camera"
: > "$android/system/build.prop"
ln -s /vendor "$android/system/vendor"
ln -s /system_ext "$android/system/system_ext"
ln -s /system/etc "$android/etc"
if [ -r "$hal/vendor/etc/camera/camxoverridesettings.txt" ]; then
    cat "$hal/vendor/etc/camera/camxoverridesettings.txt" > "$android/camxoverridesettings.txt"
    printf '\ndisableCVPDriver=1\n' >> "$android/camxoverridesettings.txt"
fi
for name in null random urandom hwbinder binder vndbinder; do : > "$android/dev/$name"; done
"$runtime/bin/camera-property-service" --seed "$android/dev/__properties__"
"$runtime/bin/camera-property-service" "$android/dev/__properties__" "$android/dev/socket/property_service" > "$scope/property.log" 2>&1 3<&- &
property_service=$!
for _ in 1 2 3 4 5; do
    [ ! -S "$android/dev/socket/property_service" ] || break
    sleep 1
done
test -S "$android/dev/socket/property_service"
kill -0 "$property_service"
if [ -x "$runtime/receive-android-logdw" ]; then
    target=$scope/logdw.log
    if [ "$mode" = daemon ]; then target=/dev/null; fi
    if [ "$mode" = capture ]; then
        target=$scope/logdw.fifo
        mkfifo -m 0600 "$target"
        awk -v retained="${MARBLE_CAMERA_TRACE_DIR:-$scope}/vendor.log" '{
            low = tolower($0)
            if (low !~ /serial|fuseid|module.*info|otp|caldata|dump/) {
                print >> retained
                close(retained)
                if (low ~ /^(camx|chiusecase|gralloc)/ &&
                    low ~ /submitrequest|streamon|startpipeline|activatepipeline|processcapturerequest|cslhw|buffer.*request|signaling.*fence|\[error/) {
                    print "marble_camera_vendor_live=" $0

                }
            }
        }' < "$target" 3<&- &
        log_filter=$!
    fi
    "$runtime/receive-android-logdw" "$android/dev/socket/logdw" > "$target" 2>&1 3<&- &
    log_receiver=$!
    for _ in 1 2 3; do [ ! -S "$android/dev/socket/logdw" ] || break; sleep 1; done
    test -S "$android/dev/socket/logdw"
fi
for path in /sys/class/video4linux/* /sys/bus/media/devices/* /sys/class/kgsl/kgsl-3d0; do
    [ -r "$path/dev" ] || continue
    name=${path##*/}
    IFS=: read -r major minor < "$path/dev"
    mknod -m 0600 "$nodes/$name" c "$major" "$minor"
    : > "$android/dev/$name"
done
mount -t binder binder "$fds"
mounted=yes
"$runtime/bin/create-hwbinder" "$fds/binder-control"
chmod 0600 "$fds/marble-hwbinder"
loader=$runtime/lib/ld-linux-aarch64.so.1
"$loader" --library-path "$runtime/lib" "$runtime/bin/probe-camera-hidl-services" "$fds/marble-hwbinder" > "$scope/registry.log" 2>&1 3<&- &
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
"$loader" --library-path "$runtime/lib" "$runtime/bin/marble-camera-aidl-registry" "$fds/vndbinder" > "$scope/vndmanager.log" 2>&1 3<&- &
manager_vnd=$!
"$loader" --library-path "$runtime/lib" "$runtime/bin/marble-camera-aidl-registry" "$fds/binder" > "$scope/systemmanager.log" 2>&1 3<&- &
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
persist=/sys/class/block/sdf7
if ! grep -Fsqx PARTNAME=persist "$persist/uevent"; then
    persist=
    for block in /sys/class/block/*; do
        grep -Fsqx PARTNAME=persist "$block/uevent" || continue
        test -z "$persist" || { echo "Multiple persist partitions" >&2; exit 1; }
        persist=$block
    done
    test -n "$persist" || { echo "Missing persist partition" >&2; exit 1; }
fi
IFS=: read -r major minor < "$persist/dev"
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
unshare -m /bin/sh "$0" --allocator "$android" "$nodes" "$fds" > "$scope/allocator.log" 2>&1 3<&- &
allocator_pid=$!
allocators_ready() {
    for iface in 'android.hardware.graphics.allocator@4.0::IAllocator' 'vendor.qti.hardware.display.allocator@4.0::IQtiAllocator'; do
        grep -Fxq "marble_camera_hidl_interface=$iface/default" "$scope/registry.log" || return 1
    done
}
for _ in 1 2 3 4 5; do
    kill -0 "$allocator_pid"
    if allocators_ready; then break; fi
    sleep 1
done
allocators_ready
install -m 0500 "$bundle/camera-frame-probe" "$android/camera-frame-probe"
if [ "$mode" = capture ] && [ -n "${MARBLE_CAMERA_TRACE_DIR:-}" ]; then
    for log in registry allocator property systemmanager vndmanager; do
        cp "$scope/$log.log" "$MARBLE_CAMERA_TRACE_DIR/$log.log"
    done
    sync
fi
rc=0
set -- unshare -m /bin/sh "$0" --capture "$android" "$nodes" "$fds" "$camera_id" "$mode"
if [ "$mode" = daemon ]; then
    "$@" || rc=$?
else
    run_timeout 45 "$@" || rc=$?
fi
printf 'marble_frame_test=%s|mode=%s|exit=%s\n' "$camera_id" "$mode" "$rc"
test "$rc" -eq 0
if [ "$mode" = capture ]; then
    test "$(wc -c < "$android/frame.nv12")" -eq 460800
    test "$(wc -c < "$android/frame.ppm")" -eq 921615
    for ext in nv12 ppm; do
        # Copy to a private temp on the destination filesystem before publishing.
        file=$(mktemp "/tmp/.marble-cam$camera_id.XXXXXX")
        cat "$android/frame.$ext" > "$file" || { rm -f "$file"; exit 1; }
        mv -fT "$file" "/tmp/marble-cam$camera_id.$ext" || { rm -f "$file"; exit 1; }
    done
    cat /proc/sys/kernel/random/boot_id > "/run/marble-camera-frame-$camera_id.ready"
fi
