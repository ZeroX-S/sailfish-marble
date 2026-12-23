#!/bin/sh
# Inspect peripheral readiness without changing the device state.
set -eu

case "${1:-}" in
    wifi)
        pci=/sys/bus/pci/devices/0000:01:00.0
        [ "$(cat "$pci/device")" = 0x1103 ]
        [ "$(basename "$(readlink "$pci/driver")")" = cnss_pci ]
        for iface in "$pci"/net/*; do
            [ -d "$iface" ] || continue
            device=${iface##*/}
            if command -v iw >/dev/null 2>&1; then
                iw dev "$device" info 2>/dev/null | grep -Eq '^[[:space:]]*type managed$' || continue
            else
                case "$device" in wlan[0-9]*|wlp[0-9]*) ;; *) continue ;; esac
            fi
            printf 'marble_halium_wlan=interface-ready|name=%s|driver=cnss_pci\n' "$device"
            exit 0
        done
        exit 1
        ;;
    audio)
        for path in /sys/class/sound/card*/id; do
            [ -r "$path" ] || continue
            card=${path%/id}
            case "$(readlink -f "$card")" in
                */soc:spf_core_platform/*:sound/sound/card*)
                    index=${card##*card}
                    [ -e "/dev/snd/controlC$index" ] || exit 1
                    printf 'marble_halium_audio=alsa-ready|card=%s|id=%s\n' "$index" "$(cat "$path")"
                    exit 0
                    ;;
            esac
        done
        exit 1
        ;;
    audio-pulse)
        uid=$(id -u)
        if [ "$uid" = 0 ]; then
            printf '%s\n' 'marble_halium_audio=blocked|reason=requires-audio-session-user' >&2
            exit 1
        fi
        for node in /dev/aud_pasthru_adsp /dev/msm_audio_ion; do
            if [ ! -c "$node" ] || [ ! -r "$node" ] || [ ! -w "$node" ]; then
                printf 'marble_halium_audio=blocked|reason=audioreach-access|node=%s\n' "$node" >&2
                exit 1
            fi
        done
        if [ ! -r /dev/dma_heap/system ]; then
            printf '%s\n' 'marble_halium_audio=blocked|reason=audioreach-access|node=/dev/dma_heap/system' >&2
            exit 1
        fi
        socket=/run/user/$uid/pulse/native
        if [ ! -S "$socket" ]; then
            printf 'marble_halium_audio=blocked|reason=pulse-socket-missing|socket=%s\n' "$socket" >&2
            exit 1
        fi
        sinks=$(pactl --server="unix:$socket" list short sinks)
        sources=$(pactl --server="unix:$socket" list short sources)
        speaker=$(printf '%s\n' "$sinks" | awk '$2 ~ /^alsa_output\..*\.HiFi__Speaker__sink$/ && $3 == "module-alsa-card.c" {print $2; exit}')
        mic=$(printf '%s\n' "$sources" | awk '$2 ~ /^alsa_input\..*\.HiFi__Mic__source$/ && $3 == "module-alsa-card.c" {print $2; exit}')
        if [ -z "$speaker" ] || [ -z "$mic" ]; then
            printf '%s\n' 'marble_halium_audio=blocked|reason=builtin-hifi-endpoints-missing' >&2
            exit 1
        fi
        printf 'marble_halium_audio=pulse-endpoints-ready|sink=%s|source=%s\n' "$speaker" "$mic"
        ;;
    audio-suppliers)
        amplifiers=0
        bound=0
        for compatible in /sys/bus/i2c/devices/*/of_node/compatible; do
            [ -r "$compatible" ] || continue
            tr '\000' '\n' < "$compatible" | grep -Fxq awinic,aw882xx_smartpa || continue
            node=${compatible%/of_node/compatible}
            driver=$(readlink "$node/driver") || driver=unbound
            amplifiers=$((amplifiers + 1))
            if [ "$driver" != unbound ]; then bound=$((bound + 1)); fi
            printf 'marble_halium_aw882xx|device=%s|driver=%s\n' "${node##*/}" "${driver##*/}"
        done
        for node in /sys/bus/soundwire/devices/pm8350b-swr-haptics.* \
                    /sys/bus/soundwire/devices/wcd938x-slave.*; do
            [ -e "$node" ] || continue
            driver=$(readlink "$node/driver") || driver=unbound
            printf 'marble_halium_soundwire|device=%s|driver=%s\n' "${node##*/}" "${driver##*/}"
        done
        [ "$amplifiers:$bound" = 2:2 ]
        ;;
    bluetooth)
        for path in /sys/class/bluetooth/hci*; do
            [ -d "$path" ] || continue
            adapter=${path##*/}
            powered=$(busctl --system --timeout=3 get-property org.bluez "/org/bluez/$adapter" \
                org.bluez.Adapter1 Powered)
            case "$powered" in 'b true'|'b false') ;; *) exit 1 ;; esac
            printf 'marble_halium_bluetooth=bluez-ready|adapter=%s|powered=%s\n' "$adapter" "${powered#b }"
            exit 0
        done
        exit 1
        ;;
    sensors)
        for sensor in accelerometer light proximity gyroscope magnetometer; do
            [ -c "/dev/input/marble-$sensor" ] || exit 1
        done
        printf '%s\n' 'marble_halium_sensors=input-ready|nodes=5'
        ;;
    power)
        [ -r /sys/class/power_supply/battery/capacity ]
        [ -r /sys/power/mem_sleep ]
        printf 'marble_halium_power=kernel-ready|capacity=%s|mem_sleep=%s\n' \
            "$(cat /sys/class/power_supply/battery/capacity)" "$(cat /sys/power/mem_sleep)"
        ;;
    camera-kernel)
        for path in /dev/media*; do
            [ -c "$path" ] || continue
            printf 'marble_halium_camera=media-device-present|node=%s\n' "${path##*/}"
            exit 0
        done
        exit 1
        ;;
    camera)
        [ -r /usr/lib64/gstreamer-1.0/libgstmarblecamera.so ]
        [ -r /usr/lib64/qt5/plugins/video/declarativevideobackend/libgstmarblevideobackend.so ]
        [ -r /usr/share/applications/jolla-camera.desktop ]
        state=absent
        if [ -S /usr/share/jolla-camera/marble.sock ]; then state=listening; fi
        printf 'marble_halium_camera=assets-ready|socket=%s\n' "$state"
        ;;
    modem-kernel)
        for path in /sys/class/remoteproc/remoteproc*/name; do
            [ -r "$path" ] || continue
            case "$(cat "$path")" in
                *.remoteproc-mpss|modem)
                    printf 'marble_halium_modem=remoteproc-present|state=%s\n' "$(cat "${path%/name}/state")"
                    exit 0
                    ;;
            esac
        done
        exit 1
        ;;
    modem-bridge)
        ref=/usr/share/marble-halium-peripherals/reference/modem-bridge
        [ -r "$ref/usr/libexec/marble-modem/ipa-firmware.sha256" ]
        [ -r "$ref/usr/lib/systemd/system/marble-radio-hal.service" ]
        [ -r /lib/firmware/ipa_fws.mdt ]
        state=absent
        if [ -S /run/marble-p3-hal/socket/property_service ]; then state=present; fi
        printf 'marble_halium_modem=reference-ready|radio-property-socket=%s\n' "$state"
        ;;
    gnss-bridge)
        ref=/usr/share/marble-halium-peripherals/reference/gnss-bridge
        [ -r "$ref/usr/lib/systemd/system/marble-geoclue-bridge.socket" ]
        state=absent
        if [ -S /run/marble-p3-hal/socket/property_service ]; then state=present; fi
        printf 'marble_halium_gnss=reference-ready|radio-property-socket=%s\n' "$state"
        ;;
    fingerprint-bridge)
        ref=/usr/share/marble-halium-peripherals/reference/fingerprint-bridge
        [ -r "$ref/usr/lib/systemd/system/marble-fp-hal.service" ]
        for node in /dev/goodix_fp /dev/goodix_fpctl /dev/goodixfp; do
            [ -c "$node" ] || continue
            printf 'marble_halium_fingerprint=device-present|node=%s\n' "$node"
            exit 0
        done
        exit 1
        ;;
    touch-power)
        for path in /sys/class/input/event*/device/name; do
            [ -r "$path" ] || continue
            grep -Ei 'goodix|xiaomi_touch' "$path" >/dev/null || continue
            event=${path%/device/name}
            [ -r /sys/power/mem_sleep ]
            printf 'marble_halium_touch_power=input-present|event=%s|mem_sleep=%s\n' \
                "${event##*/}" "$(cat /sys/power/mem_sleep)"
            exit 0
        done
        exit 1
        ;;
    *) exit 2 ;;
esac
