#!/bin/sh
# Keep the native socket active for a bounded Jolla Camera test in the RAM root.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
umask 077

fail()
{
    printf 'marble_native_camera_stage=blocked|reason=%s\n' "$1" >&2
    exit 1
}

[ "$#" -eq 4 ] || { printf 'Usage: %s BOOT_ID RUN_ID VIDEO_NODE SECONDS\n' "$0" >&2; exit 2; }
boot=$1 run=$2 node=$3 duration=$4
case "$duration" in ''|*[!0-9]*) fail invalid-duration ;; esac
[ "$duration" -gt 0 ] && [ "$duration" -le 1200 ] || fail invalid-duration
[ "$(id -u)" = 0 ] && [ "$(uname -r)" = 7.2.8 ] || fail kernel-identity
[ "$(cat /proc/sys/kernel/random/boot_id)" = "$boot" ] || fail boot-identity
[ -f /marble-net/session-kept ] && [ "$(cat /marble-net/mainline-identity)" = "$run physical marble" ] || fail ram-identity
case "$node" in /dev/video*) ;; *) fail invalid-video-node ;; esac
case "${node#/dev/video}" in ''|*[!0-9]*) fail invalid-video-node ;; esac
[ -c "$node" ] || fail missing-video-node
rpm -q jolla-camera qt5-qtmultimedia-plugin-mediaservice-gstcamerabin ohm-plugin-resolver >/dev/null || fail missing-sailfish-camera-packages
for name in org.maemo.resource.manager org.sailfishos.sailjaild1; do
    gdbus call --system --timeout 3 --dest org.freedesktop.DBus --object-path /org/freedesktop/DBus \
        --method org.freedesktop.DBus.NameHasOwner "$name" | grep -Fxq '(true,)' || fail "missing-$name"
done
[ -x /marble-net/.watchdog/busybox ] || fail missing-runtime-tools
bb=/marble-net/.watchdog/busybox

payload=$(realpath "$(dirname "$0")")
case "$payload" in /run/marble-imx355-id.??????/native-camera-payload) ;; *) fail payload-path ;; esac
video_plugin_dir=/usr/lib64/qt5/plugins/video/declarativevideobackend
for target in / "$payload" /run/systemd/system /usr/lib64/gstreamer-1.0 "$video_plugin_dir" /usr/share/jolla-camera; do
    [ "$(findmnt -nr -o FSTYPE --target "$target")" = tmpfs ] || fail target-not-ram
done
cd "$payload"
sha256sum -c SHA256SUMS >/dev/null || fail payload-digest
video_source=plugins/libgstmarblevideobackend.so
printf '16111ba037887d1c97af769eb38ffd52d95c5c010f8b97131085658a15e1b9f8  %s\n' "$video_source" |
    sha256sum -c >/dev/null || fail qt-video-backend-digest
[ ! -e /usr/share/jolla-camera/marble.sock ] || fail socket-in-use

runtime=/run/marble-native-camera
units=/run/systemd/system
plugin=/usr/lib64/gstreamer-1.0/libgstmarblecamera.so
video_plugin=$video_plugin_dir/libgstmarblevideobackend.so
socket=marble-native-camera.socket
service=marble-native-camera.service
for unit in "$socket" "$service"; do
    [ "$(systemctl show -p LoadState --value "$unit")" = not-found ] || fail units-in-use
done
new_plugin=no
new_video_plugin=no
if [ -e "$plugin" ] || [ -L "$plugin" ]; then
    cmp -s "$plugin" plugins/libgstmarblecamera.so || fail camera-plugin-conflict
else
    new_plugin=yes
fi
if [ -e "$video_plugin" ] || [ -L "$video_plugin" ]; then
    cmp -s "$video_plugin" "$video_source" || fail qt-video-backend-conflict
else
    new_video_plugin=yes
fi
mkdir -m 0755 "$runtime" || fail native-camera-in-use
registered=no
published=no
published_video=no

cleanup()
{
    rc=$?
    trap - EXIT
    set +e
    if [ "$registered" = yes ]; then
        if ! "$bb" timeout -k 2 15 systemctl stop "$socket" "$service"; then
            printf 'marble_native_camera_stage_cleanup=blocked|reason=stop-failed\n' >&2
            exit 1
        fi
        rm -f -- "$units/$socket" "$units/$service" || rc=1
        systemctl daemon-reload || rc=1
    fi
    if [ "$published" = yes ]; then rm -f -- "$plugin" || rc=1; fi
    if [ "$published_video" = yes ]; then rm -f -- "$video_plugin" || rc=1; fi
    rm -rf -- "$runtime" || rc=1
    if [ "$rc" -eq 0 ]; then printf 'marble_native_camera_stage_cleanup=ready\n'; fi
    exit "$rc"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

install -m 0755 marble-native-camera-worker dispatch-camera check-camera-grant serve.sh "$runtime/"
install -m 0644 camera.env "$runtime/"
printf 'MARBLE_NATIVE_CAMERA_NODE=%s\n' "$node" > "$runtime/device.env"
if [ "$new_plugin" = yes ]; then
    published=yes
    install -m 0644 plugins/libgstmarblecamera.so "$plugin"
fi
if [ "$new_video_plugin" = yes ]; then
    published_video=yes
    install -m 0644 "$video_source" "$video_plugin"
fi
registered=yes
install -m 0644 "$socket" "$service" "$units/"
systemctl daemon-reload
since=$(date +%s)
"$bb" timeout -k 2 10 systemctl start "$socket" || fail socket-start
systemctl is-active --quiet "$socket" || fail socket-inactive
printf 'marble_native_camera_stage=ready|boot_id=%s|node=%s|environment=%s/camera.env\n' "$boot" "$node" "$runtime"
while [ "$duration" -gt 0 ] && [ ! -f "$runtime/stop" ]; do
    sleep 1
    duration=$((duration - 1))
done
journalctl --no-pager -o cat -u "$service" --since "@$since"
