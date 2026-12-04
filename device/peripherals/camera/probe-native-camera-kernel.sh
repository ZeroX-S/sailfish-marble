#!/bin/sh
set -eu

test "$#" -eq 1
test "$(id -u)" -eq 0
test "$(cat /proc/sys/kernel/random/boot_id)" = "$1"
grep -Fxq ID=sailfishos /etc/sailfish-release
bundle=$(CDPATH='' cd "$(dirname "$0")" && pwd)
test "$(cat "$bundle/kernel.release")" = "$(uname -r)"
(cd "$bundle" && sha256sum -c SHA256SUMS >/dev/null)

while IFS= read -r module; do
    name=$(printf '%s' "${module%.ko}" | tr '-' '_')
    if [ ! -d "/sys/module/$name" ]; then
        modprobe "$name"
        printf 'marble_camera_module_loaded=%s\n' "$name"
    fi
done < "$bundle/modules.load"

has_video_node()
{
    wanted=$1
    for path in /sys/class/video4linux/video*/name; do
        [ -r "$path" ] || continue
        if grep -Fxq "$wanted" "$path"; then return 0; fi
    done
    return 1
}

for _ in 1 2 3 4 5 6 7 8; do
    if has_video_node cam-req-mgr && has_video_node cam_sync; then break; fi
    sleep 1
done
clock=/sys/bus/platform/devices/ade0000.clock-controller
test "$(basename "$(readlink "$clock/driver")")" = cam_cc-waipio
has_video_node cam-req-mgr
has_video_node cam_sync

sensors=0
subdevices=0
for path in /sys/class/video4linux/v4l-subdev*; do
    [ -r "$path/name" ] || continue
    name=$(cat "$path/name")
    subdevices=$((subdevices + 1))
    if [ "$name" = cam-sensor-driver ]; then sensors=$((sensors + 1)); fi
    printf 'marble_camera_v4l=%s|name=%s|dev=%s\n' "${path##*/}" "$name" "$(cat "$path/dev")"
done
test "$sensors" -eq 4
test "$subdevices" -eq 24
media_devices=0
for path in /sys/bus/media/devices/media*; do
    [ -r "$path/dev" ] || continue
    printf 'marble_camera_media=%s|dev=%s\n' "${path##*/}" "$(cat "$path/dev")"
    media_devices=$((media_devices + 1))
done
test "$media_devices" -eq 2
printf 'marble_camera_kernel=ready|mode=device-enumeration|sensors=%s|subdevices=%s\n' "$sensors" "$subdevices"
