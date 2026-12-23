#!/bin/sh
# Compare hardware CRCs for two known framebuffers on Marble's active DSI output.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
umask 077

fail()
{
    printf 'marble_dpu_scanout_crc=blocked|reason=%s\n' "$1" >&2
    exit 1
}

[ "$#" = 2 ] || fail 'expected BOOT_ID and PROBE_NATIVE_DRM'
boot=$1
probe=$2
[ "$(cat /proc/sys/kernel/random/boot_id)" = "$boot" ] || fail boot-id
read -r _ profile board < /marble-net/mainline-identity
[ "$profile:$board:$(uname -r)" = physical:marble:7.2.8 ] || fail hardware
[ -x "$probe" ] && [ -c /dev/dri/card1 ] || fail display-device
if pidof lipstick >/dev/null; then fail drm-master-in-use; fi
bb=/marble-net/.watchdog/busybox

if ! mountpoint -q /sys/kernel/debug; then
    mount -t debugfs debugfs /sys/kernel/debug
fi
debug=/sys/kernel/debug/dri/1
[ -r "$debug/state" ] && [ "$(cat /sys/class/drm/card1-DSI-1/status)" = connected ] ||
    fail dsi-state
scratch=$(mktemp -d /run/marble-dpu-crc.XXXXXXXX)
worker=
control=
prior=
cleanup()
{
    status=$?
    trap - EXIT
    if [ -n "$worker" ]; then wait "$worker" || status=1; fi
    if [ -n "$control" ]; then printf '%s\n' "$prior" > "$control" || status=1; fi
    rm -f -- "$scratch/scanout" "$scratch/state" "$scratch/samples" "$scratch/lm" "$scratch/encoder" \
        "$scratch/first" "$scratch/second"
    rmdir -- "$scratch"
    exit "$status"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

fetch_state()
{
    fb=$1
    crtc=$2
    # SM8450 catalog SSPP offsets, relative to the DPU node at 0xae01000.
    pipes=$(awk -v fb="fb=$fb" '/^plane\[/ { selected=0 }
        /^crtc\[/ { exit }
        $1 == fb { selected=1 }
        selected && $1 ~ /^sspp\[[0-9]+\]=/ { sub(/^.*=/, "", $1); print $1 }' "$scratch/state")
    for pipe in $pipes; do
        case "$pipe" in
            sspp_0) base=0xae05000 ;; sspp_1) base=0xae07000 ;;
            sspp_2) base=0xae09000 ;; sspp_3) base=0xae0b000 ;;
            sspp_8) base=0xae25000 ;; sspp_9) base=0xae27000 ;;
            sspp_10) base=0xae29000 ;; sspp_11) base=0xae2b000 ;;
            *) fail unknown-fetch-pipe ;;
        esac
        if "$bb" --list | grep -Fxq devmem && [ -c /dev/mem ]; then
            printf 'marble_dpu_fetch|pipe=%s|fb=%s|src_size=%s|out_size=%s|address=%s|stride=%s|format=%s\n' \
                "$pipe" "$fb" "$("$bb" devmem "$((base + 0x00))" 32)" \
                "$("$bb" devmem "$((base + 0x0c))" 32)" "$("$bb" devmem "$((base + 0x14))" 32)" \
                "$("$bb" devmem "$((base + 0x24))" 32)" "$("$bb" devmem "$((base + 0x30))" 32)" >&2
        fi
    done
    ctl_pair=$(awk -v name="$crtc" '/^(plane|crtc|connector)\[/ { selected=0 }
        /^crtc\[/ && $2 == name { selected=1 }
        selected && $1 ~ /^lm\[0\]=/ { sub(/^.*=/, "", $1); lm=$1 }
        selected && $1 ~ /^ctl\[0\]=/ { sub(/^.*=/, "", $1); print $1, lm; exit }' "$scratch/state")
    set -- $ctl_pair
    [ "$#" = 2 ] || return 0
    case "$1:$2" in [0-5]:[0-5]) ;; *) fail unknown-layer-mixer ;; esac
    ctl=$((0xae16000 + $1 * 0x1000))
    layer=$((ctl + $2 * 4))
    [ "$2" != 5 ] || layer=$((ctl + 0x24))
    if "$bb" --list | grep -Fxq devmem && [ -c /dev/mem ]; then
        printf 'marble_dpu_layer|fb=%s|mixer=%s|ctl=%s|layer=%s|layer_ext=%s|fetch=%s|active=%s\n' \
            "$fb" "$2" "$1" "$("$bb" devmem "$layer" 32)" \
            "$("$bb" devmem "$((ctl + 0x40 + $2 * 4))" 32)" \
            "$("$bb" devmem "$((ctl + 0x0fc))" 32)" "$("$bb" devmem "$((ctl + 0x130))" 32)" >&2
    fi
}

capture()
{
    pattern=$1
    position=$2
    record=
    for _ in $(seq 1 40); do
        if [ -s "$scratch/scanout" ]; then
            record=$(sed -n '/^marble_scanout=active|/p' "$scratch/scanout" | sed -n "${position}p")
        fi
        [ -z "$record" ] || break
        kill -0 "$worker" 2>/dev/null || break
        sleep 0.25
    done
    if [ -z "$record" ]; then
        cat "$scratch/scanout" >&2
        fail no-active-framebuffer
    fi
    printf '%s\n' "$record" >&2
    id=$(printf '%s\n' "$record" | sed -n 's/.*|crtc=\([0-9][0-9]*\)|.*/\1/p')
    [ -n "$id" ] || fail no-crtc-id
    fb=$(printf '%s\n' "$record" | sed -n 's/.*|framebuffer=\([0-9][0-9]*\)$/\1/p')
    [ -n "$fb" ] || fail no-framebuffer-id
    cat "$debug/state" > "$scratch/state"
    crtc=$(awk -v marker="crtc[$id]:" '$1 == marker { print $2; exit }' "$scratch/state")
    case "$crtc" in crtc-[0-9]*) ;; *) fail no-crtc-index ;; esac
    crc=$debug/$crtc/crc
    if [ -z "$control" ]; then
        prior=$(sed -n 's/\*$//p' "$crc/control")
        # MSM DPU does not enumerate sources in this kernel. DRM starts in auto.
        prior=${prior:-auto}
        control=$crc/control
    fi
    [ "$control" = "$crc/control" ] || fail crtc-changed
    connected=$(awk '/^connector\[/ { active = ($2 == "DSI-1") }
        active && /^[[:space:]]*crtc=/ { sub(/^[[:space:]]*crtc=/, ""); print; exit }' "$scratch/state")
    [ "$connected" = "$crtc" ] || fail dsi-crtc-mismatch
    fetch_state "$fb" "$crtc"

    for source in lm encoder; do
        printf '%s\n' "$source" > "$control" || fail crc-source
        "$bb" timeout -k 1 2 "$bb" head -n 10 "$crc/data" > "$scratch/samples" || fail crc-read
        # DRM terminates each CRC record with a newline and a NUL byte.
        tr -d '\000' < "$scratch/samples" | awk '$2 ~ /^0x[0-9a-fA-F]+$/ {
            value=$2; for (i=3; i<=NF; i++) value=value "/" $i; print value
        }' "$scratch/samples" | tail -4 > "$scratch/$source"
        [ "$(wc -l < "$scratch/$source")" -eq 4 ] || fail crc-sample-count
        value=$(sort -u "$scratch/$source")
        [ "$(printf '%s\n' "$value" | wc -l)" -eq 1 ] || fail unstable-pattern-crc
        printf 'marble_dpu_pattern_crc|boot_id=%s|pattern=%s|source=%s|crc=%s\n' \
            "$boot" "$pattern" "$source" "$value" >&2
        printf '%s\n' "$value"
    done
}

"$probe" --scanout-pair /dev/dri/card1 > "$scratch/scanout" 2>&1 &
worker=$!
capture first 1 > "$scratch/first"
capture second 2 > "$scratch/second"
wait "$worker" || fail scanout-restore
worker=
if ! awk 'FNR == 2 && NR == FNR { original = $0; next }
    FNR == 2 { changed = (original != "" && original != $0) }
    END { exit !changed }' "$scratch/first" "$scratch/second"; then
    fail unchanged-pattern-crc
fi
printf 'marble_dpu_scanout_crc=ready|boot_id=%s|patterns=2|source=encoder\n' "$boot"
