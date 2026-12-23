#!/bin/sh
set -eu
umask 077

[ "$#" = 5 ]
boot=$1
media=$2
topology=$3
pattern_node=$4
format=$5
framework=no
gst=
provider_runtime=45s
media_runtime=27s
namespace_options=
case "$format" in
    nv12|jpeg|provider) ;;
    framework) format=provider; framework=yes ;;
    gst) format=provider; framework=yes; gst=--full ;;
    gst-camera) format=provider; framework=yes; gst=--camera ;;
    sailfish-app) format=provider; framework=yes; gst=--app ;;
    sailfish-app-stock) format=provider; framework=yes; gst=--app-stock ;;
    sailfish-app-capture) format=provider; framework=yes; gst=--app-capture ;;
    serve)
        [ "$pattern_node" = none ]
        format=provider
        framework=yes
        gst=--serve
        provider_runtime=infinity
        media_runtime=infinity
        namespace_options='--net --ipc --uts'
        ;;
    *) exit 2 ;;
esac
bb=/marble-net/.watchdog/busybox
[ "$(cat /proc/sys/kernel/random/boot_id)" = "$boot" ]
case "$(cat /marble-net/mainline-identity)" in
    '7b02612010000053 physical marble'|'7b02612010000054 physical marble'|\
    '7b02612010000055 physical marble'|'7b02612010000056 physical marble') ;;
    *) exit 1 ;;
esac
[ "$(findmnt -nr -o FSTYPE --target "$PWD")" = tmpfs ]
[ -c "$media" ]
guest=$(lxc-info -n android -pH)
root=/proc/$guest/root
[ "$(lxc-attach -n android -- /system/bin/id -u cameraserver </dev/null)" = 1047 ]
[ "$(lxc-attach -n android -- /system/bin/id -g camera </dev/null)" = 1006 ]
[ "$(stat -f -c %T "$root/dev")" = tmpfs ]
stage=$(mktemp -d "$root/dev/.marble-camera3.XXXXXXXX")
mountpoints=
provider_unit=
media_unit=
reset_pattern=no
started_codecs=
iris_started=no
codec2_unit=
software_codec_policy=/apex/com.android.media.swcodec/etc/seccomp_policy/mediaswcodec.policy
software_codec_policy_sha=bce4ea0fb2861332105e57631e4014ef2dc96aacd967c48d34df11e20d9696f4
software_codec_heap=/dev/dma_heap/system
software_codec_policy_bound=no
software_codec_heap_added=no
software_codec_restore_running=no
cci_delay_path=/sys/bus/platform/devices/ac15000.cci/power/autosuspend_delay_ms
saved_cci_delay=
android()
{
    "$bb" timeout -k 1 5 lxc-attach -n android -- "$@" </dev/null
}
verify_software_codec_source()
{
    printf '%s  %s\n' "$software_codec_policy_sha" "$root$software_codec_policy" | sha256sum -c -
}
wait_software_codec()
{
    for _ in $(seq 1 5); do
        if [ "$(android /system/bin/getprop init.svc.media.swcodec)" = "$1" ]; then return 0; fi
        sleep 1
    done
    return 1
}
prepare_software_avc()
{
    [ "$(readlink "/proc/$guest/ns/mnt")" != "$(readlink /proc/1/ns/mnt)" ]
    [ "$(android /system/bin/id -u mediacodec)" = 1046 ]
    awk '$5 == "/dev" && / - tmpfs tmpfs rw,/ {ok=1} END {exit !ok}' "/proc/$guest/mountinfo"
    [ -c "$software_codec_heap" ] && [ ! -L "$software_codec_heap" ]
    [ -d "$root/dev/dma_heap" ] && [ ! -L "$root/dev/dma_heap" ]
    [ ! -e "$root$software_codec_heap" ] && [ ! -L "$root$software_codec_heap" ]
    verify_software_codec_source
    install -m 0755 ./software-avc/set-codec-mount-readonly "$stage/set-swcodec-policy-readonly"
    cp "$root$software_codec_policy" "$stage/swcodec.policy"
    printf '\nrecvfrom: arg3 == 0 && arg4 == 0 && arg5 == 0\n' >> "$stage/swcodec.policy"
    chmod 0444 "$stage/swcodec.policy"
    case "$(android /system/bin/getprop init.svc.media.swcodec)" in
        running)
            software_codec_restore_running=yes
            android /system/bin/setprop ctl.stop media.swcodec
            wait_software_codec stopped
            ;;
        ''|stopped) ;;
        *) return 1 ;;
    esac
    "$bb" timeout -k 1 5 lxc-device -n android add "$software_codec_heap" "$software_codec_heap"
    software_codec_heap_added=yes
    [ "$(stat -c '%d:%i' "$software_codec_heap")" != "$(stat -c '%d:%i' "$root$software_codec_heap")" ]
    [ "$(stat -c '%t:%T' "$software_codec_heap")" = "$(stat -c '%t:%T' "$root$software_codec_heap")" ]
    chown 1046:1006 "$root$software_codec_heap"
    chmod 0600 "$root$software_codec_heap"
    android /system/bin/mount -o bind "$guest_stage/swcodec.policy" "$software_codec_policy"
    software_codec_policy_bound=yes
    android "$guest_stage/set-swcodec-policy-readonly"
    awk -v policy="$software_codec_policy" '
        $5 == policy && $6 ~ /^ro(,|$)/ {scoped=1}
        $5 == "/dev" && / - tmpfs tmpfs rw,/ {dev_rw=1}
        END {exit !(scoped && dev_rw)}
    ' "/proc/$guest/mountinfo"
}
cleanup()
{
    ret=$?
    trap - EXIT HUP INT TERM
    if [ "$gst" = --serve ]; then rm -f live-client live-client.new; fi
    if [ -n "$media_unit" ]; then
        systemctl stop "$media_unit" || ret=1
        journalctl --no-pager -o cat -u "$media_unit" -n 50 || :
        while IFS='|' read -r prop value; do
            current=$(lxc-attach -n android -- /system/bin/getprop "$prop" </dev/null) || ret=1
            if [ "$current" != "$value" ]; then
                lxc-attach -n android -- /system/bin/setprop "$prop" "$value" </dev/null || ret=1
            fi
        done < camera3-properties
    fi
    if [ -n "$provider_unit" ]; then
        systemctl stop "$provider_unit" || ret=1
        journalctl --no-pager -o cat -u "$provider_unit" -n 100 > camera3-provider-log || ret=1
        cat camera3-provider-log
        if grep -Eq ' FATAL |status=6/ABRT|result .core-dump' camera3-provider-log; then
            ret=1
        fi
    fi
    for codec in $started_codecs; do
        lxc-attach -n android -- /system/bin/setprop ctl.stop "$codec" </dev/null || ret=1
        for _ in $(seq 1 5); do
            state=$(lxc-attach -n android -- /system/bin/getprop "init.svc.$codec" </dev/null)
            [ "$state" = stopped ] && break
            sleep 1
        done
        [ "$state" = stopped ] || ret=1
    done
    if [ "$software_codec_policy_bound" = yes ]; then
        android /system/bin/umount "$software_codec_policy" || ret=1
        verify_software_codec_source || ret=1
    fi
    if [ "$software_codec_heap_added" = yes ]; then
        "$bb" timeout -k 1 5 lxc-device -n android del "$software_codec_heap" "$software_codec_heap" || ret=1
    fi
    if [ "$software_codec_restore_running" = yes ]; then
        android /system/bin/setprop ctl.start media.swcodec && wait_software_codec running || ret=1
    fi
    if [ -n "$codec2_unit" ]; then
        systemctl stop "$codec2_unit" || ret=1
        journalctl --no-pager -o cat -u "$codec2_unit" -n 70 || :
    fi
    if [ "$iris_started" = yes ]; then
        sh ./phone-iris-codec.sh stop "$boot" "$guest" || ret=1
    fi
    if [ "$reset_pattern" = yes ]; then
        "$bb" timeout -k 1 4 ./v4l2-ctl -d "$pattern_node" --set-ctrl=test_pattern=0 || ret=1
    fi
    if [ -n "$saved_cci_delay" ]; then
        printf '%s\n' "$saved_cci_delay" > "$cci_delay_path" || ret=1
    fi
    for file in $mountpoints; do
        unlink "$file" || ret=1
    done
    rm -r -- "$stage" || ret=1
    printf 'marble_android_camera3_cleanup|result=%s\n' "$ret"
    exit "$ret"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
if [ "$gst" = --serve ]; then trap 'exit 0' TERM; fi

start_codec()
{
    codec=$1
    grep -Fxq "service $codec $2" "$root$3"
    state=$(lxc-attach -n android -- /system/bin/getprop "init.svc.$codec" </dev/null)
    case "$state" in
        ''|stopped)
            started_codecs="$codec $started_codecs"
            lxc-attach -n android -- /system/bin/setprop ctl.start "$codec" </dev/null
            ;;
        running) ;;
        *) return 1 ;;
    esac
}
chmod 0755 "$stage"
install -d -m 0755 "$stage/dev" "$stage/dev/dma_heap"
install -m 0755 ./android-camera3/probe-android-camera3 "$stage/probe"
cp -R ./android-camera3/runtime/. "$stage/"
find "$stage/lib64" "$stage/libexec" "$stage/share" -type d -exec chmod 0755 {} +
find "$stage/lib64" "$stage/libexec" "$stage/share" -type f -exec chmod 0644 {} +
chmod 0755 "$stage/libexec/libcamera/softisp_ipa_proxy"

{
    printf '%s\n' "$media"
    awk '/device node name \/dev\/(v4l-subdev|video)[0-9]+$/ {print $NF}' "$topology"
} | sort -u > camera3-nodes
[ -s camera3-nodes ]
if [ "$pattern_node" != none ]; then
    printf '%s\n' "$pattern_node" | grep -Eq '^/dev/v4l-subdev[0-9]+$'
    grep -Fxq "$pattern_node" camera3-nodes
fi
while IFS= read -r file; do
    printf '%s\n' "$file" | grep -Eq '^/dev/(media|video|v4l-subdev)[0-9]+$'
    [ -c "$file" ] && [ ! -L "$file" ]
    name=${file##*/}
    target=$root/dev/$name
    [ ! -L "$target" ]
    if [ ! -e "$target" ]; then
        (set -C; : > "$target")
        mountpoints="$mountpoints $target"
    else
        [ -c "$target" ] && [ "$(stat -c '%t:%T' "$target")" = "$(stat -c '%t:%T' "$file")" ]
    fi
    numbers=$(stat -c '%t:%T' "$file")
    "$bb" mknod -m 0660 "$stage/dev/$name" c "$((0x${numbers%:*}))" "$((0x${numbers#*:}))"
    chown 1047:1006 "$stage/dev/$name"
done < camera3-nodes
[ -d "$root/dev/dma_heap" ]
for name in system qcom,system; do
    file=/dev/dma_heap/$name
    [ -c "$file" ] && [ ! -L "$file" ] || continue
    numbers=$(stat -c '%t:%T' "$file")
    "$bb" mknod -m 0660 "$stage/dev/dma_heap/$name" c "$((0x${numbers%:*}))" "$((0x${numbers#*:}))"
    chown 1047:1006 "$stage/dev/dma_heap/$name"
done
[ -c "$stage/dev/dma_heap/system" ]

# Camera1 can reconfigure preview while the CCI controller is still active
# from the preceding stream. The IMX355 session uses a shorter idle delay.
saved_cci_delay=$(cat "$cci_delay_path")
printf '20\n' > "$cci_delay_path"
[ "$(cat "$cci_delay_path")" = 20 ]
printf 'marble_camera_cci_autosuspend|old_ms=%s|active_ms=20\n' "$saved_cci_delay"

guest_stage=${stage#"$root"}
set -- /usr/bin/nsenter --target "$guest" --mount --pid --root --wd $namespace_options -- \
    /system/bin/env "LD_LIBRARY_PATH=$guest_stage/lib64:/apex/com.android.vndk.v32/lib64:/vendor/lib64" \
    "LIBCAMERA_IPA_MODULE_PATH=$guest_stage/lib64/libcamera/ipa" \
    "LIBCAMERA_IPA_PROXY_PATH=$guest_stage/libexec/libcamera" \
    "LIBCAMERA_IPA_CONFIG_PATH=$guest_stage/share/libcamera/ipa" \
    "LIBCAMERA_ANDROID_HAL_CONFIG=$guest_stage/share/camera_hal.yaml" \
    "$guest_stage/probe" "$guest_stage/lib64/libcamera-hal.so" "$guest_stage/dev" "$pattern_node" "$format"
if [ "$format" != provider ]; then
    ulimit -c 0
    "$bb" timeout -k 2 38 "$@"
    exit
fi

provider=android.hardware.camera.provider@2.7::ICameraProvider/legacy/1
provider_state=$(lxc-attach -n android -- /system/bin/getprop init.svc.vendor.camera-provider-2-7 </dev/null)
case "$provider_state" in ''|stopped) ;; *) exit 1 ;; esac
[ "$(lxc-attach -n android -- /system/bin/getprop ro.hardware.camera </dev/null)" = xiaomi ]
[ "$(stat -Lc '%t:%T' /dev/hwbinder)" = "$(stat -Lc '%t:%T' "$root/dev/hwbinder")" ]
original=$(sha256sum "$root/vendor/lib64/hw/camera.xiaomi.so")
provider_unit=marble-camera-provider-${stage##*.}.service
systemd-run --quiet --unit="$provider_unit" --property="RuntimeMaxSec=$provider_runtime" \
    --property=TimeoutStopSec=3s --property=LimitCORE=0 "$@"
for _ in $(seq 1 12); do
    systemctl is-active --quiet "$provider_unit" || exit 1
    "$bb" timeout -k 1 4 lxc-attach -n android -- /system/bin/lshal list --neat -itp > camera3-services 2>&1 || :
    if awk -v name="$provider" '$1 == name && $2 == "hwbinder" && $3 ~ /^[0-9]+$/ {
                                    print; found = 1
                                } END { exit !found }' camera3-services > camera3-provider; then break; fi
    sleep 1
done
[ -s camera3-provider ]
cat camera3-provider
if [ "$framework" = yes ]; then
    media_mode=--check
    if [ "$pattern_node" != none ]; then
        [ -x ./v4l2-ctl ]
        reset_pattern=yes
        "$bb" timeout -k 1 4 ./v4l2-ctl -d "$pattern_node" --set-ctrl=test_pattern=2
        "$bb" timeout -k 1 4 ./v4l2-ctl -d "$pattern_node" --get-ctrl=test_pattern |
            grep -Fx 'test_pattern: 2 (Eight Vertical Colour Bars)'
        media_mode=--preview
    fi
    [ "$(lxc-attach -n android -- /system/bin/id -u media </dev/null)" = 1013 ]
    [ -x "$root/system/bin/minimediaservice" ] && [ -f "$root/system/lib64/libdroidmedia.so" ]
    install -m 0755 ./android-camera3/probe-droidmedia-camera "$stage/media-probe"
    if lxc-attach -n android -- /system/bin/service check media.camera </dev/null | grep -Fq 'media.camera: found'; then exit 1; fi
    for prop in persist.camera.shutter.disable persist.media.metrics.enabled camera.fifo.disable; do
        value=$(lxc-attach -n android -- /system/bin/getprop "$prop" </dev/null)
        printf '%s|%s\n' "$prop" "$value"
    done > camera3-properties
    media_unit=marble-camera-framework-${stage##*.}.service
    systemd-run --quiet --unit="$media_unit" --property="RuntimeMaxSec=$media_runtime" \
        --property=TimeoutStopSec=3s --property=LimitCORE=0 \
        /usr/bin/nsenter --target "$guest" --mount --pid --root --wd $namespace_options -- \
            "$guest_stage/media-probe" --minimedia
    media_ready=no
    for _ in $(seq 1 10); do
        systemctl is-active --quiet "$media_unit"
        if lxc-attach -n android -- /system/bin/service check media.camera </dev/null |
            grep -Fx 'Service media.camera: found'; then
            media_ready=yes
            break
        fi
        sleep 1
    done
    [ "$media_ready" = yes ]
    if [ "$gst" = --full ]; then
        [ "$(lxc-attach -n android -- /system/bin/id -u mediacodec </dev/null)" = 1046 ]
        [ "$(lxc-attach -n android -- /system/bin/id -g mediadrm </dev/null)" = 1031 ]
        iris_started=yes
        sh ./phone-iris-codec.sh start "$boot" "$guest"
        start_codec vendor.media.omx /vendor/bin/hw/android.hardware.media.omx@1.0-service \
            /vendor/etc/init/android.hardware.media.omx@1.0-service.rc
        codec2_state=$(lxc-attach -n android -- /system/bin/getprop init.svc.vendor-qti-media-c2-hal-1-0 </dev/null)
        case "$codec2_state" in ''|stopped) ;; *) exit 1 ;; esac
        codec2_unit=marble-iris-codec2-${stage##*.}.service
        systemd-run --quiet --unit="$codec2_unit" --property=RuntimeMaxSec=38s \
            --property=TimeoutStopSec=3s --property=LimitCORE=0 \
            /usr/bin/nsenter --target "$guest" --mount --pid --root --wd -- \
                "$guest_stage/media-probe" --codec2
        start_codec media.swcodec /apex/com.android.media.swcodec/bin/mediaswcodec \
            /apex/com.android.media.swcodec/etc/init.rc
        for _ in $(seq 1 6); do
            "$bb" timeout -k 1 3 lxc-attach -n android -- /system/bin/lshal list --neat -itp > camera3-omx 2>&1 || :
            if grep -q 'android.hardware.media.omx@1.0::IOmxStore/default' camera3-omx &&
                grep -q 'android.hardware.media.c2@1.0::IComponentStore/default' camera3-omx; then break; fi
            sleep 1
        done
        grep -E '^android.hardware.media.(omx@1.0::IOmxStore|c2@1.0::IComponentStore)/' camera3-omx
    fi
    case "$gst" in
    --app|--app-stock|--app-capture|--serve)
        start_codec vendor.media.omx /vendor/bin/hw/android.hardware.media.omx@1.0-service \
            /vendor/etc/init/android.hardware.media.omx@1.0-service.rc
        if [ "$gst" = --serve ] && [ -x ./software-avc/set-codec-mount-readonly ]; then
            prepare_software_avc
        fi
        start_codec media.swcodec /apex/com.android.media.swcodec/bin/mediaswcodec \
            /apex/com.android.media.swcodec/etc/init.rc
        for _ in $(seq 1 6); do
            "$bb" timeout -k 1 2 lxc-attach -n android -- /system/bin/lshal list --neat -i --types=b > camera3-omx 2>&1 || :
            if grep -q 'android.hardware.media.omx@1.0::IOmxStore/default' camera3-omx &&
                grep -q 'android.hardware.media.c2@1.0::IComponentStore/software' camera3-omx; then break; fi
            sleep 1
        done
        grep -x 'android.hardware.media.omx@1.0::IOmxStore/default' camera3-omx
        grep -x 'android.hardware.media.c2@1.0::IComponentStore/software' camera3-omx
        case "$gst" in
            --app) camera_mode=--camera-only ;;
            --app-stock) camera_mode=--stock-plugin ;;
            --app-capture) camera_mode=--capture ;;
            --serve)
                [ "$original" = "$(sha256sum "$root/vendor/lib64/hw/camera.xiaomi.so")" ]
                systemctl start ohmd.service
                systemctl is-active --quiet "$provider_unit"
                systemctl is-active --quiet "$media_unit"
                dbus-send --system --print-reply --reply-timeout=1500 --dest=org.freedesktop.DBus \
                    /org/freedesktop/DBus org.freedesktop.DBus.NameHasOwner string:org.maemo.resource.manager |
                    grep -q 'boolean true'
                if [ "$software_codec_policy_bound" = yes ]; then
                    printf 'marble_halium_camera_avc=ready|boot_id=%s|encoder=android-c2|heap_owner=1046\n' "$boot"
                fi
                if [ -x ./android-camera3/probe-live-camera ]; then
                    install -m 0755 ./android-camera3/probe-live-camera "$stage/live-probe"
                    printf '%s\n%s\n' "$guest" "$guest_stage" > live-client.new
                    mv -f live-client.new live-client
                fi
                sensors=$(cat sensors 2>/dev/null || printf '%s\n' imx355)
                printf 'marble_halium_camera_service=ready|boot_id=%s|sensor=%s|media=android\n' "$boot" "$sensors"
                systemd-notify --pid="$$" --ready
                while systemctl is-active --quiet "$provider_unit" &&
                    systemctl is-active --quiet "$media_unit"; do
                    sleep 2
                done
                exit 1
                ;;
        esac
        sh ./phone-sailfish-camera-app.sh ./sailfish-gst "$boot" "$camera_mode"
        ;;
    '')
        "$bb" timeout -k 1 10 /usr/bin/nsenter --target "$guest" --mount --pid --root --wd \
            --setuid 100000 --setgid 100000 -- /system/bin/env \
            LD_LIBRARY_PATH=/apex/com.android.i18n/lib64 "$guest_stage/media-probe" "$media_mode"
        ;;
    *) sh ./phone-sailfish-gst-camera.sh ./sailfish-gst "$gst" ;;
    esac
    [ "$original" = "$(sha256sum "$root/vendor/lib64/hw/camera.xiaomi.so")" ]
    exit
fi

[ -x ./provider-client/bin/probe-camera-provider ] && [ -x ./provider-client/lib/ld-linux-aarch64.so.1 ]
"$bb" timeout -k 2 12 ./provider-client/lib/ld-linux-aarch64.so.1 \
    --library-path ./provider-client/lib ./provider-client/bin/probe-camera-provider /dev/hwbinder
[ "$original" = "$(sha256sum "$root/vendor/lib64/hw/camera.xiaomi.so")" ]
printf 'marble_android_camera_provider=ready|boot_id=%s|transport=hwbinder|instance=legacy/1\n' "$boot"
