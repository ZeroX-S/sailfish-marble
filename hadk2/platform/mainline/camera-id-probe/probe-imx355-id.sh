#!/bin/sh
# Run from a verified module payload in /run on the identified physical RAM boot.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
umask 077

fail()
{
    printf 'marble_imx355_id=blocked|reason=%s\n' "$1" >&2
    exit 1
}

sensor_bars=no
hal_format=nv12
case "$#:${3:-}" in
    2:) mode=id ;;
    3:--media-topology) mode=media ;;
    3:--capture) mode=capture ;;
    3:--capture-bars) mode=capture; sensor_bars=yes ;;
    3:--android-camera3) mode=hal ;;
    3:--android-camera3-bars) mode=hal; sensor_bars=yes ;;
    3:--android-camera3-jpeg-bars) mode=hal; sensor_bars=yes; hal_format=jpeg ;;
    3:--android-camera3-provider) mode=hal; hal_format=provider ;;
    3:--android-camera3-framework) mode=hal; hal_format=framework ;;
    3:--android-camera3-preview) mode=hal; hal_format=framework; sensor_bars=yes ;;
    3:--android-camera3-gst-preview) mode=hal; hal_format=gst; sensor_bars=yes ;;
    3:--android-camera3-gst-camera) mode=hal; hal_format=gst-camera; sensor_bars=yes ;;
    3:--android-camera3-sailfish-app) mode=hal; hal_format=sailfish-app; sensor_bars=yes ;;
    3:--android-camera3-sailfish-app-stock) mode=hal; hal_format=sailfish-app-stock; sensor_bars=yes ;;
    3:--android-camera3-sailfish-app-capture) mode=hal; hal_format=sailfish-app-capture; sensor_bars=yes ;;
    4:--native-camera) mode=native ;;
    4:--native-camera-bars) mode=native; sensor_bars=yes ;;
    *) printf 'Usage: %s BOOT_ID RUN_ID [--media-topology | --capture | --capture-bars | --android-camera3 | --android-camera3-bars | --android-camera3-jpeg-bars | --android-camera3-provider | --android-camera3-framework | --android-camera3-preview | --android-camera3-gst-preview | --android-camera3-gst-camera | --android-camera3-sailfish-app | --android-camera3-sailfish-app-stock | --android-camera3-sailfish-app-capture | --native-camera SECONDS | --native-camera-bars SECONDS]\n' "$0" >&2; exit 2 ;;
esac
[ "$(id -u)" = 0 ] && [ "$(uname -r)" = 7.2.8 ] || fail kernel-identity
[ "$(cat /proc/sys/kernel/random/boot_id)" = "$1" ] || fail boot-identity
[ "$(cat /marble-net/mainline-identity)" = "$2 physical marble" ] || fail boot-profile
root=$(findmnt -nr -o SOURCE,FSTYPE --mountpoint /)
case "$root" in
    *' tmpfs')
        [ -f /marble-net/session-kept ] || fail ram-identity
        ;;
    /dev/loop[0-9]*' ext4')
        [ "$mode" != native ] && [ -s /marble-net/sidecar-root ] &&
            [ ! -e /marble-net/sidecar-storage ] || fail sidecar-identity
        ;;
    *) fail unsupported-root ;;
esac
payload=$(realpath "$(dirname "$0")")
case "$payload" in /run/marble-imx355-id.??????) ;; *) fail payload-path ;; esac
[ "$(findmnt -nr -o FSTYPE --target "$payload")" = tmpfs ] || fail payload-not-ram
cd "$payload"
sha256sum -c SHA256SUMS >/dev/null || fail payload-digest
if [ "$mode" != id ]; then [ -x ./media-ctl ] || fail missing-media-ctl; fi
if [ "$mode" = capture ] || [ "$mode" = native ]; then
    [ -r ./capture-imx355.sh ] && [ -x ./v4l2-ctl ] || fail missing-capture-tools
fi
if [ "$mode" = native ]; then
    [ -r ./native-camera-payload/stage-ram-camera.sh ] || fail missing-native-camera-payload
fi
if [ "$mode" = hal ]; then
    [ -x ./android-camera3/probe-android-camera3 ] && [ -r ./phone-android-camera3.sh ] ||
        fail missing-android-camera-payload
fi

dt=/sys/firmware/devicetree/base/soc@0
pmic=$dt/geniqup@9c0000/i2c@994000/pmic@c
sensor=$dt/cci@ac15000/i2c-bus@0/camera@1a
mod=marble_imx355_id_overlay
clock_driver=camcc_sm8450
clock_owned=no
trace_mount=$payload/tracefs
trace=
mounted=no
attempted=no
bb=/marble-net/.watchdog/busybox
[ -x "$bb" ] || fail missing-runtime-tools
read -r start_uptime _ < /proc/uptime

check_idle_tree()
{
    for node in "$pmic" "$sensor" "$dt/rsc@17a00000/regulators-4" \
        "$dt/clock-controller@ade0000" "$dt/cci@ac15000" "$dt/cci@ac16000" \
        "$dt/isp@acb6000" "$dt/phy@ace4000"; do
        [ -r "$node/status" ] && [ "$(tr -d '\000' < "$node/status")" = disabled ] || return 1
    done
}

unbind_camera_consumers()
{
    # A driver unbind can runtime-resume its device. Leave CAMCC and the
    # power domains enabled until both capture consumers have detached.
    if sensor_dev=$(find_i2c_driver "$(readlink -f "$sensor")" imx355); then
        "$bb" timeout -k 2 8 sh -c 'printf "%s\n" "$1" > "$2"' sh "${sensor_dev##*/}" "$sensor_dev/driver/unbind" || return 1
    fi
    camss_driver=/sys/bus/platform/drivers/qcom-camss
    if [ -L "$camss_driver/acb6000.isp" ]; then
        "$bb" timeout -k 2 8 sh -c 'printf "%s\n" "$1" > "$2"' sh acb6000.isp "$camss_driver/unbind" || return 1
    fi
}

cleanup()
{
    result=$?
    consumers_detached=yes
    trap - EXIT
    set +e
    if [ -n "$trace" ]; then
        printf '0\n' > "$trace/tracing_on"
        cat "$trace/trace"
        rmdir "$trace" || result=1
    fi
    if [ "$mounted" = yes ]; then umount "$trace_mount" || result=1; fi
    if [ "$attempted" = yes ]; then
        if [ "$mode" = native ] && systemctl is-active --quiet marble-native-camera.service; then
            printf 'marble_imx355_id_cleanup=blocked|reason=native-camera-service-active\n' >&2
            exit 1
        fi
        if [ -d "/sys/module/$mod" ]; then
            unbind_camera_consumers || consumers_detached=no
            "$bb" timeout -k 2 12 rmmod "$mod" || result=1
        fi
        if ! check_idle_tree || [ -d "/sys/module/$mod" ]; then
            printf 'marble_imx355_id_cleanup=blocked|reason=overlay-state\n' >&2
            exit 1
        fi
        dmesg | awk -v start="$start_uptime" '
            /^\[/ {
                line=$0
                sub(/^\[[[:space:]]*/, "", line)
                if (line + 0 >= start &&
                    /marble_imx355|imx355|pm8008|ac15000\.cci|ade0000\.clock-controller|cam_cc_mclk1_clk|remove subdomain/)
                    print
            }'
    fi
    if [ "$clock_owned" = yes ] && [ -d "/sys/module/$clock_driver" ]; then
        # Clock registration consumes static init data. Reload the module before another probe.
        if ! "$bb" timeout -k 2 12 rmmod "$clock_driver" || [ -d "/sys/module/$clock_driver" ]; then
            printf 'marble_imx355_id_cleanup=blocked|reason=camcc-module-removal\n' >&2
            exit 1
        fi
    fi
    if [ "$consumers_detached" = no ]; then
        printf 'marble_imx355_id_cleanup=blocked|reason=camera-consumer-unbind\n' >&2
        exit 1
    fi
    if [ "$attempted" = yes ]; then
        printf 'marble_imx355_id_cleanup=ready|overlay=removed|camera_dt=disabled|camcc=unloaded\n'
    fi
    exit "$result"
}

find_i2c_driver()
{
    for dev in /sys/bus/i2c/devices/*; do
        [ -L "$dev/of_node" ] && [ -L "$dev/driver" ] || continue
        [ "$(readlink -f "$dev/of_node")" = "$1" ] || continue
        driver=$(readlink "$dev/driver")
        [ "${driver##*/}" = "$2" ] || return 1
        printf '%s\n' "$dev"
        return 0
    done
    return 1
}

check_ecm()
{
    [ "$(cat /sys/class/udc/a600000.usb/state)" = configured ]
}

enable_sensor_bars()
{
    subdev=$("$bb" timeout -k 1 4 ./media-ctl -d "$1" -e "imx355 $2") || return 1
    case "$subdev" in /dev/v4l-subdev*) ;; *) return 1 ;; esac
    [ -c "$subdev" ] || return 1
    "$bb" timeout -k 1 4 ./v4l2-ctl -d "$subdev" --set-ctrl=test_pattern=2 || return 1
    pattern=$("$bb" timeout -k 1 4 ./v4l2-ctl -d "$subdev" --get-ctrl=test_pattern) || return 1
    [ "$pattern" = 'test_pattern: 2 (Eight Vertical Colour Bars)' ] || return 1
    printf 'marble_imx355_test_pattern=ready|sensor=%s|pattern=eight-vertical-colour-bars\n' "$2"
}

exec 9>/run/marble-imx355-id.lock
flock -n 9 || fail another-probe
[ ! -d "/sys/module/$mod" ] || fail overlay-in-use
[ ! -d "/sys/module/$clock_driver" ] || fail camcc-module-already-loaded
check_idle_tree || fail camera-tree-not-idle
check_ecm || fail usb-ecm
grep -Fxq modules/camcc-sm8450.ko load.order || fail camcc-module-missing
printf 'marble_imx355_id_identity=ready|boot_id=%s|id=%s\n' "$1" "$2"

trap cleanup EXIT
trap 'exit 1' HUP INT TERM
while IFS= read -r module; do
    case "$module" in modules/*.ko) ;; *) fail module-path ;; esac
    [ "$(dirname "$module")" = modules ] || fail module-path
    name=${module##*/}
    name=$(printf '%s' "${name%.ko}" | tr '-' '_')
    if [ "$name" = "$clock_driver" ]; then
        [ ! -d "/sys/module/$clock_driver" ] || fail camcc-module-already-loaded
        clock_owned=yes
    fi
    if [ ! -d "/sys/module/$name" ]; then
        "$bb" timeout -k 2 10 insmod "$module" || fail "driver-$name"
    fi
done < load.order
check_idle_tree || fail pre-activation-camera-state
check_ecm || fail pre-activation-usb-state

mkdir "$trace_mount"
mount -t tracefs tracefs "$trace_mount" || fail tracefs
mounted=yes
instance=$trace_mount/instances/marble-imx355-id-$$
mkdir "$instance" || fail trace-instance
trace=$instance
printf '0\n' > "$trace/tracing_on"
for event in i2c_write i2c_reply; do
    printf '%s\n' 'addr == 26' > "$trace/events/i2c/$event/filter"
    printf '1\n' > "$trace/events/i2c/$event/enable"
done
printf '1\n' > "$trace/tracing_on"
attempted=yes
"$bb" timeout -k 2 12 insmod marble-imx355-id-overlay.ko || fail overlay-apply

sensor_node=$(readlink -f "$sensor")
pmic_node=$(readlink -f "$pmic")
phone_camera=
remaining=12
while [ "$remaining" -gt 0 ]; do
    check_ecm || fail usb-ecm
    phone_camera=$(find_i2c_driver "$sensor_node" imx355) || phone_camera=
    if [ -n "$phone_camera" ] && [ "$(cat "$phone_camera/power/runtime_status")" = suspended ]; then break; fi
    sleep 1
    remaining=$((remaining - 1))
done
if pmic_dev=$(find_i2c_driver "$pmic_node" pm8008); then
    printf 'marble_imx355_power_provider=ready|pmic=%s\n' "${pmic_dev##*/}"
fi
[ -n "$phone_camera" ] || fail sensor-driver-unbound
[ "$(cat "$phone_camera/power/runtime_status")" = suspended ] || fail sensor-not-idle
printf '0\n' > "$trace/tracing_on"
device=${phone_camera##*/}
adapter=i2c-${device%-001a}
awk -v bus="$adapter" '
    index($0, "i2c_write: " bus " #0 a=01a ") && /l=2 \[00-16\]/ { request=1 }
    index($0, "i2c_reply: " bus " #1 a=01a ") && /l=2 \[03-55\]/ && request { found=1 }
    END { exit !found }
' "$trace/trace" || fail chip-id-transaction-unobserved
printf 'marble_imx355_id=ready|boot_id=%s|device=%s|register=0x0016|chip_id=0x0355|runtime=suspended\n' "$1" "$device"
if [ "$mode" != id ]; then
    [ "$(tr -d '\000' < "$dt/isp@acb6000/status")" = okay ] || fail camss-disabled
    for node in /dev/media[0-9]*; do
        [ -c "$node" ] || continue
        topology=$("$bb" timeout -k 1 4 ./media-ctl -d "$node" -p) || continue
        if printf '%s\n' "$topology" | grep -Eq '^model[[:space:]]+Qualcomm Camera Subsystem$'; then
            printf '%s\n' "$topology"
            printf '%s\n' "$topology" | awk -v sensor="imx355 $device" '
                /^- entity / { source=(index($0, sensor " (") > 0) }
                source && /-> "msm_csiphy0":0/ && /ENABLED/ && /IMMUTABLE/ { linked=1 }
                /\/dev\/video[0-9]+/ { capture=1 }
                END { exit !(linked && capture) }
            ' || fail sensor-media-link
            printf 'marble_imx355_media=ready|boot_id=%s|node=%s|sensor=%s\n' "$1" "$node" "$device"
            if [ "$mode" = capture ]; then
                printf '1\n' > "$trace/tracing_on"
                if [ "$sensor_bars" = yes ]; then
                    enable_sensor_bars "$node" "$device" || fail sensor-test-pattern
                    sh ./capture-imx355.sh "$node" "$device" --fixed-pattern || fail sensor-capture
                else
                    sh ./capture-imx355.sh "$node" "$device" || fail sensor-capture
                fi
                check_ecm || fail capture-usb-state
            elif [ "$mode" = hal ]; then
                hal_pattern_node=none
                if [ "$sensor_bars" = yes ]; then
                    hal_pattern_node=$("$bb" timeout -k 1 4 ./media-ctl -d "$node" -e "imx355 $device") ||
                        fail sensor-test-pattern-node
                    [ -c "$hal_pattern_node" ] || fail sensor-test-pattern-node
                fi
                printf '%s\n' "$topology" > camera3-topology
                sh ./phone-android-camera3.sh "$1" "$node" camera3-topology "$hal_pattern_node" "$hal_format" ||
                    fail android-camera3
                check_ecm || fail camera3-usb-state
            elif [ "$mode" = native ]; then
                video=$(sh ./capture-imx355.sh "$node" "$device" --configure-only) || fail sensor-format
                if [ "$sensor_bars" = yes ]; then
                    enable_sensor_bars "$node" "$device" || fail sensor-test-pattern
                fi
                sh ./native-camera-payload/stage-ram-camera.sh "$1" "$2" "$video" "$4" || fail native-camera-session
                check_ecm || fail native-camera-usb-state
            fi
            exit 0
        fi
    done
    fail camss-media-node
fi
[ "$(tr -d '\000' < "$dt/isp@acb6000/status")" = disabled ] || fail camss-active
