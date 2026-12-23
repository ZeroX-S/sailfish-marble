#!/bin/sh
# Start the unmodified Sailfish Camera app with the trial camera factories.
set -eu
umask 077
export LC_ALL=C

if [ "${1:-}" = --inside ]; then
    [ "$#" = 4 ]
    scope=$2
    boot=$3
    [ "$(cat /proc/sys/kernel/random/boot_id)" = "$boot" ]
    [ "$(readlink /proc/self/ns/mnt)" != "$(readlink /proc/1/ns/mnt)" ]
    case "$scope" in /run/marble-sailfish-camera-app.????????) ;; *) exit 2 ;; esac
    mount --make-rprivate /
    if [ "$4" != --installed-video ]; then
        mount -t overlay -o "ro,nodev,nosuid,lowerdir=$scope/lib64:/usr/lib64" overlay /usr/lib64
    fi
    wayland_debug=
    software_avc=0
    pulse_source=
    if [ "$4" = --capture ] || [ "$4" = --video ] || [ "$4" = --installed-video ]; then
        mount --bind "$scope/Pictures" /home/defaultuser/Pictures
        wayland_debug=client
    fi
    if [ "$4" = --video ] || [ "$4" = --installed-video ]; then
        mount --bind "$scope/Videos" /home/defaultuser/Videos
        software_avc=1
        pulse_source=marble_camera_${scope##*.}
    fi
    if [ "$4" = --installed-video ]; then
        software_avc=$(runuser -u defaultuser -- env XDG_RUNTIME_DIR=/run/user/100000 \
            DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/100000/dbus/user_bus_socket \
            systemctl --user show-environment |
            sed -n 's/^GST_DROIDCAMSRC_ANDROID_SOFTWARE_AVC=//p')
        [ "$software_avc" = 1 ]
    fi
    cd /
    exec runuser -u defaultuser -- env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C \
        HOME=/home/defaultuser USER=defaultuser LOGNAME=defaultuser XDG_RUNTIME_DIR=/run/user/100000 \
        DBUS_SYSTEM_BUS_ADDRESS=unix:path=/run/dbus/system_bus_socket \
        DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/100000/dbus/user_bus_socket \
        QT_QPA_PLATFORM=wayland WAYLAND_DISPLAY=../../display/wayland-0 \
        QT_GSTREAMER_CAMERABIN_SRC=droidcamsrc QT_GSTREAMER_CAMERABIN_VIDEOSRC=droidcamsrc \
        MARBLE_GST_DROID_CAMERA_LIBRARY=/usr/lib64/libmarble-droid-camera-factories.so \
        GST_DROIDCAMSRC_ANDROID_SOFTWARE_AVC="$software_avc" PULSE_SOURCE="$pulse_source" \
        GST_REGISTRY="/run/user/100000/marble-camera-${scope##*.}.registry" \
        GST_REGISTRY_FORK=no GST_DEBUG_NO_COLOR=1 GST_DEBUG=droid*:4 \
        CAMERA_STARTUP_LOG=1 WAYLAND_DEBUG="$wayland_debug" \
        /usr/bin/sailjail --output=stdout -p jolla-camera.desktop /usr/bin/jolla-camera
fi

[ "$#" = 2 ] || [ "$#" = 3 ]
payload=$1
boot=$2
mode=${3:---camera-only}
video_mode=no
case "$mode" in
    --camera-only) plugin=camera-only ;;
    --stock-plugin|--capture) plugin=stock-plugin ;;
    --video) plugin=stock-plugin; video_mode=yes ;;
    --installed-video) plugin=installed-android-avc; video_mode=yes ;;
    *) exit 2 ;;
esac
[ "$(cat /proc/sys/kernel/random/boot_id)" = "$boot" ]
[ "$(findmnt -nr -o FSTYPE --target /run)" = tmpfs ]
findmnt -nr -o SOURCE,FSTYPE,OPTIONS --mountpoint / | grep -Eq '^/dev/loop[0-9]+ ext4 rw,'
[ -s /marble-net/sidecar-root ]
[ "$(id -u defaultuser)" = 100000 ]
[ -S /run/display/wayland-0 ] && [ -S /run/user/100000/dbus/user_bus_socket ]
systemctl is-active --quiet sailjaild.service
[ -z "$(pidof jolla-camera || :)" ]
dbus-send --system --type=method_call --dest=com.nokia.mce /com/nokia/mce/request \
    com.nokia.mce.request.req_display_state_on

scope=$(mktemp -d /run/marble-sailfish-camera-app.XXXXXXXX)
unit=marble-stock-camera-app-${scope##*.}.service
started_ohm=no
ohm_was_active=no
started_agent=no
policy=
audio_module=
audio_original=
audio_mute=
prior_capture_mode=
restore_capture_mode=no
reload_system_bus()
{
    dbus-send --system --print-reply --reply-timeout=1500 --dest=org.freedesktop.DBus \
        /org/freedesktop/DBus org.freedesktop.DBus.ReloadConfig >/dev/null
}
as_owner()
{
    runuser -u defaultuser -- env XDG_RUNTIME_DIR=/run/user/100000 \
        DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/100000/dbus/user_bus_socket \
        "$@"
}
cleanup()
{
    ret=$?
    trap - EXIT HUP INT TERM
    if systemctl is-active --quiet "$unit"; then systemctl stop "$unit" || ret=1; fi
    journalctl --no-pager -o cat -u "$unit" -n 25 || :
    if [ -f "$scope/application.log" ]; then
        grep -E 'CAMERA_STARTUP|wl_touch[@#][0-9]+\.(down|up)\(|qml:|[Ee]rror' "$scope/application.log" |
            tail -90 || :
    fi
    [ -z "$(pidof jolla-camera || :)" ] || ret=1
    if [ "$restore_capture_mode" = yes ]; then
        if [ -n "$prior_capture_mode" ]; then
            as_owner dconf write /apps/jolla-camera/captureMode "$prior_capture_mode" || ret=1
        else
            as_owner dconf reset /apps/jolla-camera/captureMode || ret=1
        fi
    fi
    if [ -n "$audio_original" ]; then
        as_owner pactl set-default-source "$audio_original" || ret=1
        if [ -n "$audio_mute" ]; then
            as_owner pactl set-source-mute "$audio_original" "$audio_mute" || ret=1
        fi
    fi
    if [ -n "$audio_module" ]; then
        as_owner pactl unload-module "$audio_module" || ret=1
    fi
    if [ "$started_agent" = yes ]; then
        as_owner systemctl --user stop ohm-session-agent.service || ret=1
    fi
    if [ "$started_ohm" = yes ]; then
        systemctl stop ohmd.service || ret=1
        journalctl --no-pager -o cat -u ohmd.service -n 16 || :
    fi
    if [ -n "$policy" ]; then
        unlink "$policy" || ret=1
        reload_system_bus || ret=1
    fi
    if [ "$ohm_was_active" = yes ]; then
        systemctl start ohmd.service || ret=1
    fi
    rm -f -- "/run/user/100000/marble-camera-${scope##*.}.registry" || ret=1
    rm -r -- "$scope" || ret=1
    printf 'marble_stock_camera_app_cleanup|result=%s\n' "$ret"
    exit "$ret"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
if [ "$mode" = --installed-video ]; then
    [ "$(rpm -q --qf '%{VERSION}-%{RELEASE}' adaptation-marble-halium-camera)" = 0.1-3 ]
    rpm -V adaptation-marble-halium-camera
    systemctl is-active --quiet marble-halium-camera.service
    codec_guest=$(lxc-info -n android -pH)
    [ "$codec_guest" -gt 1 ]
    codec_heap=/proc/$codec_guest/root/dev/dma_heap/system
    [ -c "$codec_heap" ] && [ "$(stat -c '%u:%g:%a' "$codec_heap")" = 1046:1006:600 ]
    awk '
        $5 == "/apex/com.android.media.swcodec/etc/seccomp_policy/mediaswcodec.policy" &&
        $6 ~ /^ro(,|$)/ {scoped=1}
        END {exit !scoped}
    ' "/proc/$codec_guest/mountinfo"
    /marble-net/.watchdog/busybox timeout -k 1 5 lxc-attach -n android -- \
        /system/bin/lshal -i --types=b </dev/null |
        grep -Fx 'android.hardware.media.c2@1.0::IComponentStore/software'
    printf 'marble_halium_camera_avc_readback=ready|boot_id=%s|encoder=android-c2|heap_owner=1046\n' "$boot"
    as_owner systemctl --user show-environment |
        grep -Fx 'GST_DROIDCAMSRC_ANDROID_SOFTWARE_AVC=1'
fi
resource_manager_ready()
{
    dbus-send --system --print-reply --reply-timeout=1500 --dest=org.freedesktop.DBus \
        /org/freedesktop/DBus org.freedesktop.DBus.NameHasOwner string:org.maemo.resource.manager |
        grep -q 'boolean true'
}
if ! resource_manager_ready; then
    if systemctl is-active --quiet ohmd.service; then ohm_was_active=yes; fi
    candidate=/etc/dbus-1/system.d/marble-camera-resource-probe.conf
    [ ! -e "$candidate" ] && [ ! -L "$candidate" ] || exit 1
    install -m 0644 ./marble-camera-resource.conf "$candidate"
    policy=$candidate
    reload_system_bus
    started_ohm=yes
    systemctl restart ohmd.service
    for _ in $(seq 1 4); do
        if resource_manager_ready; then break; fi
        sleep 1
    done
    resource_manager_ready
fi
if ! as_owner systemctl --user is-active --quiet ohm-session-agent.service; then
    started_agent=yes
    as_owner systemctl --user start --no-block ohm-session-agent.service
fi
chmod 0755 "$scope"
if [ "$mode" != --installed-video ]; then
    install -d -m 0755 "$scope/lib64" "$scope/lib64/gstreamer-1.0"
    install -m 0755 "$payload/lib/libgstdroid-1.0.so.0" "$scope/lib64/"
    if [ "$plugin" = stock-plugin ]; then
        install -m 0755 "$payload/plugins/libgstdroid.so" "$scope/lib64/gstreamer-1.0/"
    else
        install -m 0755 "$payload/lib/libgstmarbledroidcamera.so" "$scope/lib64/gstreamer-1.0/"
        install -m 0755 "$payload/plugins/libgstdroid.so" "$scope/lib64/libmarble-droid-camera-factories.so"
    fi
fi
if [ "$mode" = --capture ] || [ "$video_mode" = yes ]; then
    [ -x "$payload/bin/gst-launch-1.0" ] && [ -x "$payload/bin/probe-native-touch" ]
    [ -d /home/defaultuser/Pictures ] && [ ! -L /home/defaultuser/Pictures ]
    settings=$(as_owner dconf read /apps/jolla-camera/storagePath)
    case "$settings" in ''|"''") ;; *) exit 1 ;; esac
    dirs=/home/defaultuser/.config/user-dirs.dirs
    if [ -r "$dirs" ]; then
        pictures=$(sed -n 's/^XDG_PICTURES_DIR=//p' "$dirs")
        case "$pictures" in ''|'"$HOME/Pictures"'|'"/home/defaultuser/Pictures"') ;; *) exit 1 ;; esac
    fi
    install -d -o defaultuser -g "$(id -gn defaultuser)" -m 0755 "$scope/Pictures"
fi
if [ "$video_mode" = yes ]; then
    [ -d /home/defaultuser/Videos ] && [ ! -L /home/defaultuser/Videos ]
    if [ -r "$dirs" ]; then
        movies=$(sed -n 's/^XDG_VIDEOS_DIR=//p' "$dirs")
        case "$movies" in ''|'"$HOME/Videos"'|'"/home/defaultuser/Videos"') ;; *) exit 1 ;; esac
    fi
    install -d -o defaultuser -g "$(id -gn defaultuser)" -m 0755 "$scope/Videos"
    test_source=marble_camera_${scope##*.}
    audio_original=$(as_owner pactl get-default-source)
    [ -n "$audio_original" ]
    audio_mute=$(as_owner pactl get-source-mute "$audio_original" | awk '/^Mute:/ {print $2}')
    case "$audio_mute" in yes|no) ;; *) exit 1 ;; esac
    audio_module=$(as_owner pactl load-module module-null-source "source_name=$test_source" rate=48000 channels=2)
    as_owner pactl set-source-mute "$audio_original" yes
    as_owner pactl set-default-source "$test_source"
    [ "$(as_owner pactl get-default-source)" = "$test_source" ]
    prior_capture_mode=$(as_owner dconf read /apps/jolla-camera/captureMode)
    restore_capture_mode=yes
    as_owner dconf write /apps/jolla-camera/captureMode "'video'"
fi
script=$(realpath "$0")
systemd-run --quiet --unit="$unit" --property=RuntimeMaxSec=36s \
    --property=TimeoutStopSec=3s --property=LimitCORE=0 \
    --property="StandardOutput=file:$scope/application.log" --property=StandardError=inherit \
    /usr/bin/unshare -m /bin/sh "$script" --inside "$scope" "$boot" "$mode"

group=$(systemctl show --property=ControlGroup --value "$unit")
[ -n "$group" ]
top_camera()
{
    foreground=$(dbus-send --system --print-reply --reply-timeout=700 \
        --dest=org.nemomobile.compositor / org.nemomobile.compositor.privateTopmostWindowProcessId |
        awk '$1 == "int32" && $2 > 0 { print $2 }')
    [ -n "$foreground" ] && [ "$(pidof jolla-camera || :)" = "$foreground" ] &&
        grep -Fq ":$group" "/proc/$foreground/cgroup" &&
        grep -Eq '^Seccomp:[[:space:]]+2$' "/proc/$foreground/status" &&
        grep -Eq '^NoNewPrivs:[[:space:]]+1$' "/proc/$foreground/status" || return 1
    printf '%s\n' "$foreground"
}
top=
for _ in $(seq 1 12); do
    systemctl is-active --quiet "$unit" || break
    if top=$(top_camera) &&
        grep -Eq 'first (raw preview callback|frame.available)' "$scope/application.log"; then
        printf 'marble_stock_camera_app=ready|boot_id=%s|pid=%s|preview=running|sandbox=seccomp|plugin=%s\n' \
            "$boot" "$top" "$plugin"
        if [ "$mode" != --capture ] && [ "$video_mode" != yes ]; then exit; fi
        break
    fi
    top=
    sleep 1
done
if [ -z "$top" ]; then
    dbus-send --system --print-reply --reply-timeout=700 --dest=com.nokia.mce /com/nokia/mce/request \
        com.nokia.mce.request.get_tklock_mode || :
    pid=$(pidof jolla-camera || :)
    printf 'marble_stock_camera_app=blocked|boot_id=%s|stage=foreground-preview|pid=%s|plugin=%s\n' \
        "$boot" "${pid:-none}" "$plugin"
    exit 1
fi

touch_device=
for name in /sys/class/input/event*/device/name; do
    case "$(cat "$name")" in
        'Goodix Berlin Capacitive TouchScreen'|goodix_ts)
            event=${name%/device/name}
            [ -z "$touch_device" ] || exit 1
            touch_device=/dev/input/${event##*/}
            ;;
    esac
done
[ -c "$touch_device" ]
[ "$(top_camera)" = "$top" ]
if [ "$video_mode" = yes ]; then
    if [ "$mode" = --installed-video ]; then
        installed_plugin=/usr/lib64/gstreamer-1.0/libgstdroid.so
        grep -Fq " $installed_plugin" "/proc/$top/maps"
        [ "$(stat -Lc '%d:%i' "$installed_plugin")" = "$(stat -Lc '%d:%i' "/proc/$top/root$installed_plugin")" ]
    fi
    [ "$(as_owner dconf read /apps/jolla-camera/captureMode)" = "'video'" ]
    sleep 1
    [ "$(top_camera)" = "$top" ]
    "$payload/bin/probe-native-touch" "$touch_device" 500 824
    source_index=$(as_owner pactl list short sources | awk -v name="$test_source" '$2 == name {print $1}')
    [ -n "$source_index" ]
    for _ in $(seq 1 10); do
        if as_owner pactl list short source-outputs | awk -v sid="$source_index" '$2 == sid {found=1} END {exit !found}'; then
            printf 'marble_stock_camera_audio_fixture=ready|source=null\n'
            break
        fi
        sleep 0.25
    done
    as_owner pactl list short source-outputs | awk -v sid="$source_index" '$2 == sid {found=1} END {exit !found}'
    sleep 1.5
    [ "$(top_camera)" = "$top" ]
    "$payload/bin/probe-native-touch" "$touch_device" 500 824
    video=
    for _ in $(seq 1 9); do
        for file in "$scope/Videos/Camera"/*.mp4; do
            if [ -s "$file" ] && [ -f "$file" ] && [ ! -L "$file" ]; then video=$file; break; fi
        done
        [ -z "$video" ] || break
        sleep 0.5
    done
    [ -n "$video" ] && [ "$(top_camera)" = "$top" ]
    [ "$(grep -Ec 'wl_touch[@#][0-9]+\.down\(' "$scope/application.log")" -ge 2 ]
    GST_REGISTRY="$scope/video.registry" GST_REGISTRY_FORK=no \
        /marble-net/.watchdog/busybox timeout -k 1 8 "$payload/bin/gst-launch-1.0" -v \
        filesrc "location=$video" '!' qtdemux name=movie \
        movie.video_0 '!' queue '!' h264parse '!' avdec_h264 '!' fakesink name=decodedvideo sync=false silent=false \
        movie.audio_0 '!' queue '!' aacparse '!' avdec_aac '!' fakesink name=decodedaudio sync=false silent=false \
        > "$scope/video-playback.log" 2>&1 || { tail -22 "$scope/video-playback.log"; exit 1; }
    video_frames=$(grep -Ec 'decodedvideo.*last-message = chain' "$scope/video-playback.log" || :)
    audio_buffers=$(grep -Ec 'decodedaudio.*last-message = chain' "$scope/video-playback.log" || :)
    dimensions=$(sed -n 's/.*decodedvideo.*video\/x-raw.*width=(int)\([0-9]*\), height=(int)\([0-9]*\).*/\1x\2/p' \
        "$scope/video-playback.log" | head -n 1)
    [ "$video_frames" -ge 8 ] && [ "$audio_buffers" -gt 0 ]
    [ -n "$dimensions" ]
    printf 'marble_stock_camera_video=ready|boot_id=%s|pid=%s|shutter=touch|h264=%s|aac=%s|bytes=%s|size=%s\n' \
        "$boot" "$top" "$video_frames" "$audio_buffers" "$(stat -c %s "$video")" "$dimensions"
    exit
fi
"$payload/bin/probe-native-touch" "$touch_device" 500 824
for _ in $(seq 1 9); do
    [ "$(top_camera)" = "$top" ]
    set -- "$scope"/Pictures/Camera/*.jpg
    if [ "$#" = 1 ] && [ -f "$1" ] && [ ! -L "$1" ] &&
        [ "$(tail -c 2 "$1" | od -An -tx1 | tr -d ' \n')" = ffd9 ]; then
        photo=$1
        break
    fi
    sleep 1
done
if [ -n "${photo:-}" ]; then
    grep -Eq 'wl_touch[@#][0-9]+\.down\(' "$scope/application.log"
    GST_REGISTRY="$scope/jpeg.registry" GST_REGISTRY_FORK=no \
        /marble-net/.watchdog/busybox timeout -k 1 5 "$payload/bin/gst-launch-1.0" -q \
        filesrc "location=$photo" '!' jpegdec '!' 'video/x-raw,width=3272,height=2464' '!' fakesink
    digest=$(sha256sum "$photo" | awk '{print $1}')
    printf 'marble_stock_camera_capture=ready|boot_id=%s|pid=%s|shutter=touch|jpeg=decoded|size=3272x2464|sha256=%s\n' \
        "$boot" "$top" "$digest"
    exit
fi
printf 'marble_stock_camera_capture=blocked|boot_id=%s|stage=jpeg-not-saved\n' "$boot"
exit 1
