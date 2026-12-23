#!/bin/sh
# Capture four frames from the single, already identified IMX355 media graph.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C

mode=scene
case "$#:${3:-}" in
    2:) ;;
    3:--configure-only) mode=configure ;;
    3:--fixed-pattern) mode=pattern ;;
    *) printf 'Usage: %s MEDIA_NODE SENSOR [--configure-only|--fixed-pattern]\n' "$0" >&2; exit 2 ;;
esac
media=$1
sensor="imx355 $2"
bb=/marble-net/.watchdog/busybox
width=3280 height=2464
format="[fmt:SRGGB10_1X10/${width}x${height} field:none]"
raw=imx355-frames.raw
stream=imx355-stream.log
trap 'rm -f -- "$raw" "$stream"' EXIT

media_ctl()
{
    "$bb" timeout -k 2 5 ./media-ctl -d "$media" "$@"
}

media_ctl -l '"msm_csiphy0":1 -> "msm_csid0":0[1], "msm_csid0":1 -> "msm_vfe0_rdi0":0[1]'
for endpoint in "\"$sensor\":0" '"msm_csiphy0":0' '"msm_csid0":0' '"msm_csid0":1' '"msm_vfe0_rdi0":0'; do
    media_ctl -V "$endpoint $format"
done
node=$(media_ctl -e 'msm_vfe0_video0')
printf '%s\n' "$node" | grep -Eq '^/dev/video[0-9]+$'
[ -c "$node" ]

v4l2_ctl()
{
    "$bb" timeout -k 2 12 ./v4l2-ctl -d "$node" "$@"
}

v4l2_ctl --set-fmt-video="width=$width,height=$height,pixelformat=pRAA"
actual=$(v4l2_ctl --get-fmt-video)
if [ "$mode" = configure ]; then
    printf '%s\n' "$actual" >&2
else
    printf '%s\n' "$actual"
fi
printf '%s\n' "$actual" | grep -Eq "Width/Height[[:space:]]*:[[:space:]]*$width/$height$"
printf '%s\n' "$actual" | grep -Eq "Pixel Format[[:space:]]*:[[:space:]]*'pRAA'"
bytes=$(printf '%s\n' "$actual" | awk -F: '/Size Image/ {gsub(/[[:space:]]/, "", $2); print $2; exit}')
case "$bytes" in ''|*[!0-9]*) exit 1 ;; esac
[ "$bytes" -ge "$((width * height * 10 / 8))" ] && [ "$bytes" -le "$((width * height * 2))" ]
if [ "$mode" = configure ]; then
    printf '%s\n' "$node"
    exit 0
fi

controller=/sys/bus/platform/devices/ac15000.cci
remaining=30
while [ "$remaining" -gt 0 ]; do
    state=$(cat "$controller/power/runtime_status")
    if [ "$state" = suspended ]; then break; fi
    sleep 0.1
    remaining=$((remaining - 1))
done
[ "$state" = suspended ]
printf 'marble_imx355_capture_power=ready|cci=suspended-before-stream\n'
if ! v4l2_ctl --verbose --stream-mmap=4 --stream-count=4 --stream-to="$raw" > "$stream" 2>&1; then
    cat "$stream"
    exit 1
fi
cat "$stream"
[ "$(stat -c %s "$raw")" = "$((4 * bytes))" ]
awk -v bytes="$bytes" '
    /^cap dqbuf:/ {
        if ($5 != frames || $7 != bytes || (frames && $9 <= timestamp)) exit 1
        timestamp=$9
        frames++
    }
    END {if (frames != 4) exit 1}
' "$stream"
zero=$("$bb" dd if=/dev/zero bs="$bytes" count=1 2>/dev/null | sha256sum)
for index in 0 1 2 3; do
    digest=$("$bb" dd if="$raw" bs="$bytes" skip="$index" count=1 2>/dev/null | sha256sum)
    [ "$digest" != "$zero" ]
    printf '%s\n' "${digest%% *}"
done > frame-sha256
unique=$(sort -u frame-sha256 | wc -l)
if [ "$mode" = scene ]; then [ "$unique" -ge 2 ]; fi
printf 'marble_imx355_capture=ready|sensor=%s|node=%s|size=%sx%s|format=pRAA|frames=4|unique=%s|bytes_per_frame=%s|mode=%s\n' \
    "$2" "$node" "$width" "$height" "$(printf '%s' "$unique" | tr -d '[:space:]')" "$bytes" "$mode"
