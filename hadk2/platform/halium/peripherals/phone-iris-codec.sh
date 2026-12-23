#!/bin/sh
# Expose the real Iris endpoints to the Android Codec2 trial on Marble.
set -eu
umask 077

[ "$#" = 3 ]
mode=$1
boot=$2
guest=$3
parent=$(pwd -P)
case "$parent" in /run/marble-imx355-id.??????) ;; *) exit 2 ;; esac
[ "$(cat /proc/sys/kernel/random/boot_id)" = "$boot" ]
[ "$(cat /marble-net/mainline-identity)" = '7b02612010000053 physical marble' ]
[ "$(findmnt -nr -o FSTYPE --target "$parent")" = tmpfs ]
work=$parent/iris-runtime
firmware_path=/sys/module/firmware_class/parameters/path
bb=/marble-net/.watchdog/busybox
dev=/sys/bus/platform/devices/aa00000.video-codec

stop_iris()
{
    ret=0
    [ -d "$work" ] || return 0
    if [ -f "$work/nodes" ] && [ "$(lxc-info -n android -pH 2>/dev/null)" = "$guest" ]; then
        while IFS=' ' read -r name numbers; do
            case "$name" in video32|video33) ;; *) ret=1; continue ;; esac
            path="/proc/$guest/root/dev/$name"
            if [ -c "$path" ] && [ "$(stat -c '%t:%T' "$path")" = "$numbers" ]; then
                unlink "$path" || ret=1
            elif [ -e "$path" ]; then
                ret=1
            fi
        done < "$work/nodes"
    fi
    for driver in qcom_iris videocc_sm8450; do
        if [ -d "/sys/module/$driver" ]; then
            "$bb" timeout -k 1 8 "$bb" rmmod "$driver" || ret=1
        fi
    done
    if [ "$(cat "$firmware_path")" = "$work/firmware" ]; then
        printf '\n' > "$firmware_path" || ret=1
    fi
    rm -r -- "$work" || ret=1
    printf 'marble_halium_iris_cleanup|result=%s\n' "$ret"
    return "$ret"
}

case "$mode" in
    stop) stop_iris; exit ;;
    start) ;;
    *) exit 2 ;;
esac
[ "$(lxc-info -n android -pH)" = "$guest" ]
root=/proc/$guest/root
[ "$(stat -f -c %T "$root/dev")" = tmpfs ]
[ ! -d /sys/module/qcom_iris ] && [ ! -d /sys/module/videocc_sm8450 ]
[ ! -e "$root/dev/video32" ] && [ ! -L "$root/dev/video32" ]
[ ! -e "$root/dev/video33" ] && [ ! -L "$root/dev/video33" ]
[ -z "$(cat "$firmware_path")" ]
mkdir "$work"
trap 'ret=$?; stop_iris; exit "$ret"' EXIT
trap 'exit 1' HUP INT TERM

fw=/vendor/firmware/vpu20_4v.mbn
printf '%s  %s\n' 62660bdf0112255b9f180c9d8479205444206a2899fdb2a1b21b8772e5707365 "$fw" |
    sha256sum -c -
install -D -m 0644 "$fw" "$work/firmware/qcom/vpu/vpu20_4v.mbn"
printf '%s' "$work/firmware" > "$firmware_path"
"$bb" timeout -k 1 8 insmod ./iris/videocc-sm8450.ko
[ -L /sys/bus/platform/devices/aaf0000.clock-controller/driver ]
while IFS= read -r module; do
    name=$(printf '%s' "${module%.ko}" | tr '-' '_')
    if [ ! -d "/sys/module/$name" ]; then
        "$bb" timeout -k 1 12 insmod "iris/modules/$module"
    fi
done < iris/modules/load.order
[ "$(basename "$(readlink "$dev/driver")")" = qcom-iris ]

: > "$work/nodes"
for node in /sys/class/video4linux/video*; do
    [ -r "$node/name" ] || continue
    [ "$(readlink -f "$node/device")" = "$(readlink -f "$dev")" ] || continue
    source=/dev/${node##*/}
    [ -c "$source" ]
    info=$("$bb" timeout -k 1 4 ./v4l2-ctl -d "$source" --info)
    card=$(printf '%s\n' "$info" | sed -n 's/^[[:space:]]*Card type[[:space:]]*:[[:space:]]*//p')
    case "$card" in
        'Iris Decoder') alias=video32 ;;
        'Iris Encoder') alias=video33 ;;
        *) continue ;;
    esac
    numbers=$(stat -c '%t:%T' "$source")
    major=${numbers%:*}
    minor=${numbers#*:}
    printf '%s %s\n' "$alias" "$numbers" >> "$work/nodes"
    "$bb" mknod -m 0660 "$root/dev/$alias" c "$((0x$major))" "$((0x$minor))"
    chown 1046:1046 "$root/dev/$alias"
    [ "$(stat -c '%t:%T' "$root/dev/$alias")" = "$numbers" ]
    printf 'marble_halium_iris_node=ready|boot_id=%s|host=%s|android=/dev/%s\n' "$boot" "$source" "$alias"
done
grep -q '^video32 ' "$work/nodes"
grep -q '^video33 ' "$work/nodes"
trap - EXIT HUP INT TERM
