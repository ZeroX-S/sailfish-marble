#!/bin/sh
# Inspect the media discovery boundary in the pinned physical Marble RAM boot.
set -eu

blocked()
{
    printf 'marble_mainline_camera_native=blocked|reason=%s\n' "$1"
    exit 1
}

[ "$#" -eq 1 ] || { printf 'Usage: %s EXPECTED_BOOT_ID\n' "$0" >&2; exit 2; }
net=/marble-net
dt=/sys/firmware/devicetree/base
bb=$net/.watchdog/busybox
[ -f "$net/session-kept" ] && [ -x "$bb" ] && [ -r "$net/mainline-identity" ] || blocked expected-development-boot
read -r run profile board < "$net/mainline-identity"
IFS= read -r boot < /proc/sys/kernel/random/boot_id
[ "$boot" = "$1" ] && [ "$profile:$board" = physical:marble ] || blocked boot-identity
[ -r "$dt/compatible" ] || blocked board-identity
tr '\000' '\n' < "$dt/compatible" | grep -Fxq xiaomi,marble || blocked board-identity
printf 'marble_mainline_camera_identity=ready|id=%s|boot_id=%s|kernel=%s|board=marble\n' "$run" "$boot" "$(uname -r)"

status_of()
{
    if [ -r "$1/status" ]; then tr -d '\000' < "$1/status"; else printf 'okay'; fi
}

camss_dt=0
camss_nodes=0
external_phys=0
enabled_phys=0
camcc_bound=0
for node in "$dt"/soc*/*; do
    [ -r "$node/compatible" ] || continue
    compatible=$(tr '\000' '\n' < "$node/compatible")
    if printf '%s\n' "$compatible" | grep -Eq '^qcom,.*-camss$'; then
        camss_nodes=$((camss_nodes + 1))
        state=$(status_of "$node")
        printf 'marble_mainline_camera_camss_dt|node=%s|status=%s\n' "${node##*/}" "$state"
        case "$state" in ok|okay) camss_dt=$((camss_dt + 1)) ;; esac
    elif printf '%s\n' "$compatible" | grep -Eq '^qcom,.*-csi2-phy$'; then
        external_phys=$((external_phys + 1))
        case "$(status_of "$node")" in ok|okay) enabled_phys=$((enabled_phys + 1)) ;; esac
    fi
done
printf 'marble_mainline_camera_external_phys|discovered=%s|enabled=%s\n' "$external_phys" "$enabled_phys"
clock=/sys/bus/platform/devices/ade0000.clock-controller
if [ -L "$clock/driver" ]; then
    driver=$(readlink "$clock/driver")
    camcc_bound=1
    printf 'marble_mainline_camera_camcc|driver=%s\n' "${driver##*/}"
fi

cci_online=0
sensor_dt=0
for controller in "$dt"/soc*/cci@*; do
    [ -r "$controller/compatible" ] || continue
    state=$(status_of "$controller")
    printf 'marble_mainline_camera_cci|node=%s|status=%s\n' "${controller##*/}" "$state"
    case "$state" in ok|okay) cci_online=$((cci_online + 1)) ;; *) continue ;; esac
    for i2c_device in "$controller"/i2c-bus@*/*; do
        [ -r "$i2c_device/compatible" ] || continue
        case "$(status_of "$i2c_device")" in ok|okay) ;; *) continue ;; esac
        if [ -n "$(find "$i2c_device" -name remote-endpoint -type f -print)" ]; then
            sensor_dt=$((sensor_dt + 1))
            printf 'marble_mainline_camera_sensor_dt|node=%s\n' "${i2c_device##*/}"
        fi
    done
done

request_manager=absent
sync_device=absent
legacy_sensors=0
for entry in /sys/class/video4linux/*; do
    [ -r "$entry/name" ] && [ -c "/dev/${entry##*/}" ] || continue
    IFS= read -r label < "$entry/name"
    printf 'marble_mainline_camera_video_node|node=%s|name=%s\n' "${entry##*/}" "$label"
    case "$label" in
        cam-req-mgr) request_manager=present ;;
        cam_sync) sync_device=present ;;
        cam-sensor-driver) legacy_sensors=$((legacy_sensors + 1)) ;;
    esac
done
vendor_root=/run/marble-halium/root/vendor
provider=absent
if [ -x "$vendor_root/bin/hw/vendor.qti.camera.provider@2.7-service_64" ]; then provider=present; fi
app=absent
if [ -r /usr/share/applications/jolla-camera.desktop ]; then app=present; fi
capture_bridge=absent
if [ -r /usr/lib64/gstreamer-1.0/libgstmarblecamera.so ]; then capture_bridge=present; fi
printf 'marble_mainline_camera_camera3_inputs|provider=%s|jolla_camera=%s|capture_bridge=%s|request_manager=%s|sync=%s|legacy_sensors=%s\n' \
    "$provider" "$app" "$capture_bridge" "$request_manager" "$sync_device" "$legacy_sensors"
printf 'marble_mainline_camera_topology|camcc_bound=%s|camss_enabled=%s|cci_enabled=%s|sensor_endpoints=%s\n' \
    "$camcc_bound" "$camss_dt" "$cci_online" "$sensor_dt"

[ "$camss_nodes" -gt 0 ] || blocked camss-device-tree
[ "$camss_dt" -gt 0 ] || blocked camss-disabled-in-device-tree
[ "$camcc_bound" -eq 1 ] || blocked camcc-driver-unbound
[ "$cci_online" -gt 0 ] && [ "$sensor_dt" -gt 0 ] || blocked cci-sensor-wiring
command -v media-ctl >/dev/null || blocked media-topology-tool-unavailable

attempts=0
for media in /dev/media[0-9]*; do
    [ -c "$media" ] || continue
    attempts=$((attempts + 1))
    [ "$attempts" -le 8 ] || blocked media-inventory-limit
    topology=$("$bb" timeout 2 media-ctl --device "$media" --print-topology) || continue
    if printf '%s\n' "$topology" | awk '
        tolower($0) ~ /^driver[[:space:]].*camss/ { camss=1 }
        tolower($0) ~ /^model[[:space:]]+qualcomm camera subsystem[[:space:]]*$/ { camss=1 }
        /^- entity / { sensor=0 }
        /type V4L2 subdev subtype Sensor/ { sensor=1 }
        sensor && /->[[:space:]]+"/ { link=1 }
        /device node name \/dev\/video[0-9]/ { video=1 }
        END { exit !(camss && link && video) }
    '; then
        printf 'marble_mainline_camera_native=ready|gate=media-topology|node=%s\n' "$media"
        exit 0
    fi
done
blocked camss-media-graph
