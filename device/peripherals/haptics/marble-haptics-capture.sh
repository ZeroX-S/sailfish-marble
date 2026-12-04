#!/bin/sh
# Run beside the diagnostic and vendor click file from a local Linux console.
set -u
cd "$(dirname "$0")" || exit 1
out=$(mktemp -d /tmp/marble-haptics.XXXXXX) || exit 1
echo "Recording in $out"
instance=
finish() {
    rm -f "$out/display.pipe"
    if [ -n "$instance" ]; then
        echo 0 > "$instance/tracing_on"
        cat "$instance/trace" > "$out/trace.txt"
        rmdir "$instance"
    fi
}
trap finish EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
for root in /sys/kernel/tracing /sys/kernel/debug/tracing; do
    if [ -d "$root/instances" ] && mkdir "$root/instances/${out##*/}" 2>/dev/null; then
        instance="$root/instances/${out##*/}"
        break
    fi
done
if [ -n "$instance" ]; then
    echo 0 > "$instance/tracing_on"
    if grep -qw mono "$instance/trace_clock"; then
        echo mono > "$instance/trace_clock"
    fi
    cat "$instance/trace_clock" > "$out/clock.txt"
    if [ -e "$instance/events/qcom_haptics/enable" ]; then
        echo 1 > "$instance/events/qcom_haptics/enable"
    fi
    for ev in spmi_write_begin spmi_write_end spmi_read_end; do
        dir="$instance/events/spmi/$ev"
        [ -e "$dir/filter" ] || continue
        # PM8350B HAP blocks plus PMK8350 SDAM boost request/trigger.
        echo '(sid == 3 && addr >= 0xf000 && addr < 0xf300) || (sid == 0 && (addr == 0x9d42 || addr == 0x9de5))' > "$dir/filter" &&
            echo 1 > "$dir/enable"
    done
    cat "$instance/set_event" > "$out/events.txt"
    echo 1 > "$instance/tracing_on"
else
    echo "Trace instance unavailable; continuing with evdev, procfs and kernel messages."
fi
# tee the foreground test without losing its exit status in a pipeline.
mkfifo "$out/display.pipe" || exit 1
tee "$out/trials.txt" < "$out/display.pipe" &
viewer=$!
./marble-haptics-diag "${1:-/dev/input/event6}" ./effect_0.bin > "$out/display.pipe" 2>&1
result=$?
wait "$viewer" || exit 1
echo "evdev exit=$result, full trial log in $out/trials.txt"
exit "$result"
