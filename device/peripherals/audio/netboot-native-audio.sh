#!/bin/sh
set -eu

bb=/usr/local/libexec/marble-netboot/busybox
export PATH=/usr/sbin:/usr/bin:/sbin:/bin

case "$#:${1:-}" in
    1:--prepare)
        cd /marble-native-audio
        test "$(cat kernel.release)" = "$(uname -r)"
        "$bb" sha256sum -c SHA256SUMS >/dev/null
        mkdir -p /lib/firmware
        install -m 0644 firmware/aw882xx_acf.bin /lib/firmware/aw882xx_acf.bin
        while IFS= read -r file; do
            name=$(printf '%s' "${file%.ko}" | tr '-' '_')
            if [ ! -d "/sys/module/$name" ]; then
                "$bb" insmod "modules/$file"
            fi
        done < modules.load
        printf '%s\n' 'marble_native_audio=modules-ready|codec=aw882xx'
        ;;
    1:--service-locator)
        mapper=/marble-native-pd-mapper
        (cd "$mapper" && "$bb" sha256sum -c SHA256SUMS >/dev/null)
        systemd-run --unit=marble-native-pd-mapper --setenv="LD_LIBRARY_PATH=$mapper/lib" \
            "$mapper/bin/pd-mapper"
        for _ in 1 2 3 4 5; do
            if LD_LIBRARY_PATH="$mapper/lib" "$mapper/bin/qrtr-lookup" 64 |
                awk '$1 == 64 && $2 == 1 && $3 == 1 { ready = 1 } END { exit !ready }'; then
                printf '%s\n' 'marble_native_audio=service-locator-ready|qrtr_service=64|qrtr_instance=1'
                exit 0
            fi
            sleep 1
        done
        printf '%s\n' 'marble_native_audio=service-locator-failed' >&2
        journalctl --no-pager -u marble-native-pd-mapper -n 14 >&2 || :
        exit 1
        ;;
    1:--status)
        card=
        transport=
        for _ in 1 2 3 4 5 6; do
            for path in /sys/class/sound/card*; do
                [ -r "$path/id" ] || continue
                case "$(readlink -f "$path")" in
                    */soc:spf_core_platform/*:sound/sound/card*) card=$path; break ;;
                esac
            done
            for path in /sys/bus/rpmsg/devices/3000000.remoteproc-adsp:glink-edge.adsp_apps.*; do
                [ -L "$path/driver" ] || continue
                if [ "$(basename "$(readlink "$path/driver")")" = qcom,gpr ]; then
                    transport=$path
                    break
                fi
            done
            if [ -n "$card" ] && [ -n "$transport" ]; then break; fi
            sleep 1
        done
        if [ -z "$card" ] || [ -z "$transport" ]; then
            printf 'marble_native_audio=kernel-unavailable|card=%s|transport=%s\n' \
                "${card:-absent}" "${transport:-absent}" >&2
            exit 1
        fi
        index=${card##*card}
        playback=$(find /sys/class/sound -name "pcmC${index}D*p" | wc -l | tr -d ' ')
        capture=$(find /sys/class/sound -name "pcmC${index}D*c" | wc -l | tr -d ' ')
        test "$playback" -gt 0
        test "$capture" -gt 0
        printf 'marble_native_audio=kernel-ready|card=%s|id=%s|playback=%s|capture=%s|transport=gpr\n' \
            "${card##*/}" "$(cat "$card/id")" "$playback" "$capture"
        ;;
    *) exit 2 ;;
esac
