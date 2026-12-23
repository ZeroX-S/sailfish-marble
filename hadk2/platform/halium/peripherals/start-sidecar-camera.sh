#!/bin/sh
set -eu
umask 077
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin

stage=/run/marble-halium-camera
dt=/sys/firmware/devicetree/base
codec_profile=/etc/marble-halium/codec2-software
bb=/marble-net/.watchdog/busybox
[ "$(id -u)" = 0 ] && [ "$(uname -r)" = 7.2.8 ]
case "$(cat /marble-net/mainline-identity)" in
    '7b02612010000053 physical marble'|'7b02612010000054 physical marble'|\
    '7b02612010000055 physical marble'|'7b02612010000056 physical marble') ;;
    *) exit 1 ;;
esac
[ -s /marble-net/sidecar-root ] && [ ! -e /marble-net/sidecar-storage ]
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
findmnt -nr -o SOURCE,FSTYPE,OPTIONS --mountpoint / | grep -Eq '^/dev/loop[0-9]+ ext4 rw,'
[ "$(tr -d '\000' < "$dt/chosen/marble,halium-camera")" = imx355 ]
[ "$(findmnt -nr -o FSTYPE --target "$stage")" = tmpfs ]

for pair in 'vendor.xml c2_manifest_vendor.xml' 'vendor-audio.xml c2_manifest_vendor_audio.xml'; do
    set -- $pair
    host_hash=$(sha256sum "$codec_profile/$1" | awk '{print $1}')
    guest_hash=$(lxc-attach -n android -- /system/bin/toybox sha256sum "/vendor/etc/vintf/manifest/$2" |
        awk '$1 ~ /^[a-f0-9]+$/ {print $1}')
    [ -n "$host_hash" ] && [ "$guest_hash" = "$host_hash" ]
done

cd "$stage"
cp -R /usr/share/marble-halium/camera/. ./
"$bb" sha256sum -s -c SHA256SUMS
cci=$dt/soc@0/cci@ac15000
camss_driver=/sys/bus/platform/drivers/qcom-camss
phy_driver=/sys/bus/platform/drivers/qcom-mipi-csi2-phy
front_of=$cci/i2c-bus@0/camera@10
imx_of=$cci/i2c-bus@0/camera@1a

bound_sensor()
{
    for entry in /sys/bus/i2c/drivers/"$1"/*-"$2"; do
        if [ -L "$entry/of_node" ] && [ "$(readlink -f "$entry/of_node")" = "$3" ]; then
            printf '%s\n' "${entry##*/}"
            return 0
        fi
    done
    return 1
}

graph_contains()
{
    awk -v name="$1 $2" '
        /^- entity / { matching = index($0, ": " name " (") != 0 }
        matching && /device node name \/dev\/v4l-subdev[0-9]+/ { node = 1 }
        matching && /ENABLED,IMMUTABLE|IMMUTABLE,ENABLED/ { link = 1 }
        END { exit !(node && link) }
    ' topology
}

scan_camss()
{
    for media in /dev/media[0-9]*; do
        [ -c "$media" ] || continue
        if "$bb" timeout -k 1 2 ./media-ctl -d "$media" -p > topology &&
            grep -Eq '^model[[:space:]]+Qualcomm Camera Subsystem$' topology; then
            return 0
        fi
    done
    return 1
}

rebind_camss()
{
    # Early udev enumeration can precede optional sensor registration.
    if [ -L "$camss_driver/acb6000.isp" ]; then
        printf '%s\n' acb6000.isp > "$camss_driver/unbind" || return 1
    fi
    printf '%s\n' acb6000.isp > "$camss_driver/bind"
}

park_front()
{
    printf 'marble_camera_sensor=skipped|sensor=s5k3p9sp04|reason=%s\n' "$1"
    if [ -L "$camss_driver/acb6000.isp" ]; then
        printf '%s\n' acb6000.isp > "$camss_driver/unbind"
    fi
    printf '%s\n' "$front" > /sys/bus/i2c/drivers/s5k3p9sp04/unbind
    front=
}

front=
while IFS= read -r path; do
    case "$path" in modules/*.ko) ;; *) exit 1 ;; esac
    module=$(basename "$path" .ko | tr - _)
    if [ "$module" = qcom_camss ] && [ -e "$dt/chosen/xiaomi,marble-r56-1-camera" ]; then
        front=$(bound_sensor s5k3p9sp04 0010 "$front_of" || :)
        # CAMSS also waits on every enabled receiver PHY.
        if [ -n "$front" ] && [ ! -L "$phy_driver/acea000.phy" ]; then
            if [ -L "$camss_driver/acb6000.isp" ]; then
                park_front phy-not-bound
                rebind_camss
            else
                park_front phy-not-bound
            fi
        fi
        if [ -n "$front" ] && [ -L "$camss_driver/acb6000.isp" ] &&
            { ! scan_camss || ! graph_contains s5k3p9sp04 "$front"; }; then
            if ! rebind_camss; then
                park_front camss-rebind
                rebind_camss
            fi
        fi
    fi
    if [ ! -d "/sys/module/$module" ]; then
        case "$module" in
            ov64b40|s5k3p9sp04)
                if ! "$bb" insmod "$path"; then
                    printf 'marble_camera_sensor=skipped|sensor=%s|reason=insmod\n' "$module"
                fi ;;
            *) "$bb" insmod "$path" ;;
        esac
    fi
done < load.order

for attempt in 1 2 3 4 5 6 7 8 9 10 11 12; do
    imx=$(bound_sensor imx355 001a "$imx_of" || :)
    if [ -n "$imx" ] && scan_camss && graph_contains imx355 "$imx"; then
        sensors=imx355
        if [ -n "$front" ] && graph_contains s5k3p9sp04 "$front"; then
            sensors=$sensors,s5k3p9sp04
        fi
        rear=$(bound_sensor ov64b40 0010 "$cci/i2c-bus@1/camera@10" || :)
        if [ -n "$rear" ] && graph_contains ov64b40 "$rear"; then
            sensors=$sensors,ov64b40
        fi
        printf '%s\n' "$media" > media-device
        printf '%s\n' "$sensors" > sensors
        boot=$(cat /proc/sys/kernel/random/boot_id)
        exec /bin/sh ./phone-android-camera3.sh "$boot" "$media" topology none serve
    fi
    # If adding the front receiver left the r56 async notifier incomplete,
    # remove it before CAMSS retries with the original IMX355 graph.
    if [ "$attempt" = 4 ] && [ -n "$front" ]; then
        park_front camss-notifier
        rebind_camss
    fi
    sleep 1
done
printf 'marble_halium_camera_service=blocked|reason=imx355-media-link\n' >&2
exit 1
