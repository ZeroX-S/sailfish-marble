#!/bin/sh
set -eu

usage()
{
    printf '%s\n' "usage: $0 EXPECTED_BOOT_ID --run [LOG_DIRECTORY]" >&2
    exit 2
}

# Bound the sysfs read and leave its stdout available to the caller.
run_timeout()
(
    seconds=$1
    shift
    "$@" &
    child=$!
    (
        sleep "$seconds" &
        sleeper=$!
        trap 'kill "$sleeper" 2>/dev/null || :; wait "$sleeper" 2>/dev/null || :; exit 0' TERM
        wait "$sleeper" || exit
        kill -KILL "$child" 2>/dev/null || :
    ) </dev/null >/dev/null &
    watchdog=$!
    status=0
    wait "$child" || status=$?
    kill "$watchdog" 2>/dev/null || :
    wait "$watchdog" 2>/dev/null || :
    exit "$status"
)

[ "$#" -ge 2 ] && [ "$#" -le 3 ] || usage
expected_boot=$1
[ "$2" = --run ] || usage
log_parent=${3:-/var/log/marble-suspend}
case "$expected_boot" in
    ????????-????-????-????-????????????) ;;
    *) usage ;;
esac

[ "$(id -u)" -eq 0 ]
grep -Fxq ID=sailfishos /etc/sailfish-release
grep -Fqx VERSION_ID=5.3.0.22 /etc/sailfish-release
[ "$(cat /proc/sys/kernel/random/boot_id)" = "$expected_boot" ]
[ "$(uname -r)" = 5.10.245-gki-g992742f9cdcc ]

bundle=$(CDPATH='' cd "$(dirname "$0")/.." && pwd)
(cd "$bundle" && sha256sum -c SHA256SUMS >/dev/null)
clock=$bundle/suspend/boottime-minus-monotonic
test -x "$clock"

release=$(uname -r)
cnss=/lib/modules/$release/extra/marble/cnss2.ko
test -r "$cnss"
printf '%s  %s\n' \
    b082d4e0848dd4e355d13ba0bcdaaccbb8001ca7e692b5658601532f135866d0 "$cnss" | sha256sum -c -

state=/sys/power/state
mem_sleep=/sys/power/mem_sleep
stats=/sys/power/suspend_stats
rtc=/sys/class/rtc/rtc0
usb=/sys/class/power_supply/usb/online
role=/sys/class/usb_role/a600000.ssusb-role-switch/role
dwc=/sys/bus/platform/devices/a600000.dwc3/power/runtime_status
touch=/sys/class/touch/touch_dev/gesture_double_tap_enabled
test -r "$state" -a -r "$mem_sleep" -a -d "$stats"
test -r "$rtc/wakealarm" -a -r "$rtc/since_epoch"
test "$(cat "$rtc/device/power/wakeup")" = enabled
test -r "$usb" -a -r "$role" -a -r "$dwc"
test "$(cat "$usb")" = 0
if [ "$(cat "$role")" = device ] && [ "$(cat "$dwc")" != suspended ]; then
    printf 'marble_suspend=blocked|reason=usb-controller-active|role=%s|runtime=%s\n' \
        "$(cat "$role")" "$(cat "$dwc")" >&2
    exit 1
fi
test "$(cat "$touch")" = 1
grep -Fq s2idle "$mem_sleep"
grep -Fq deep "$mem_sleep"
grep -qw freeze "$state"
grep -qw mem "$state"
test -r "$stats/success"
case "$(cat "$rtc/wakealarm")" in 0|'') ;; *)
    printf 'marble_suspend=blocked|reason=rtc-alarm-already-armed\n' >&2
    exit 1 ;;
esac
command -v iw >/dev/null 2>&1
command -v dbus-send >/dev/null 2>&1
command -v mount >/dev/null 2>&1
command -v umount >/dev/null 2>&1

wifi_snapshot()
{
    iw dev wlan0 link 2>/dev/null | awk '
        /Connected to/ { bssid = $3 }
        /freq:/ { frequency = $2 }
        END { if (bssid != "" && frequency != "") print bssid, frequency }
    '
}

set -- $(wifi_snapshot)
[ "$#" -eq 2 ] || {
    printf 'marble_suspend=blocked|reason=wlan0-not-associated\n' >&2
    exit 1
}
wifi_bssid=$1
wifi_frequency=$2
case "$wifi_frequency" in *[!0-9]*|'') exit 1 ;; esac
[ "$wifi_frequency" -ge 5000 ] && [ "$wifi_frequency" -lt 5925 ] || {
    printf 'marble_suspend=blocked|reason=wlan0-not-5ghz|frequency=%s\n' "$wifi_frequency" >&2
    exit 1
}

rtc_irqs()
{
    awk '$NF == "pm8xxx_rtc_alarm" {
        for (i = 2; i < NF; ++i)
            if ($i ~ /^[0-9]+$/) total += $i
        found = 1
    }
    END { if (found) print total + 0; else print -1 }' /proc/interrupts
}

touch_irqs()
{
    awk 'tolower($0) ~ /goodix|touch/ {
        for (i = 2; i < NF; ++i)
            if ($i ~ /^[0-9]+$/) total += $i
        found = 1
    }
    END { if (found) print total + 0; else print -1 }' /proc/interrupts
}

remoteproc_snapshot()
{
    for path in /sys/class/remoteproc/remoteproc*; do
        [ -r "$path/name" ] && [ -r "$path/state" ] || continue
        printf '%s|%s|%s\n' "$(basename "$path")" "$(cat "$path/name")" "$(cat "$path/state")"
    done
}

rpmsg_count()
{
    count=0
    for path in /sys/bus/rpmsg/devices/*pcie_drv*; do
        [ -d "$path" ] || continue
        count=$((count + 1))
    done
    printf '%s\n' "$count"
}

wifi_counters()
{
    printf '%s %s\n' \
        "$(cat /sys/class/net/wlan0/statistics/rx_bytes)" \
        "$(cat /sys/class/net/wlan0/statistics/tx_bytes)"
}

export DBUS_SYSTEM_BUS_ADDRESS=unix:path=/run/dbus/system_bus_socket
policy=string:/system/osso/dsm/display/autosuspend_policy
mce()
{
    method=$1
    shift
    dbus-send --system --reply-timeout=2000 --print-reply --dest=com.nokia.mce \
        /com/nokia/mce/request "com.nokia.mce.request.$method" "$@"
}

old_policy=$(mce get_config "$policy" | awk '/variant/ { print $NF; exit }')
[ -n "$old_policy" ] || {
    printf 'marble_suspend=blocked|reason=mce-policy-unreadable\n' >&2
    exit 1
}
test "$old_policy" = 1
old_display=$(mce get_display_status | awk -F'"' '/string/ { print $2; exit }')
[ -n "$old_display" ] || {
    printf 'marble_suspend=blocked|reason=mce-display-unreadable\n' >&2
    exit 1
}

old_mem_sleep=$(sed -n 's/.*\[\([^]]*\)\].*/\1/p' "$mem_sleep")
case "$old_mem_sleep" in s2idle|shallow|deep) ;; *) exit 1 ;; esac

case "$log_parent" in /var/log/marble-suspend|/var/log/marble-suspend/*) ;; *)
    printf 'marble_suspend=blocked|reason=log-path-outside-var-log\n' >&2
    exit 2 ;;
esac
mkdir -p "$log_parent"
umask 077
run_id=$(date -u +%Y%m%dT%H%M%SZ)
log_dir=$log_parent/$run_id
mkdir "$log_dir"

printf 'marble_suspend_probe=ready|boot_id=%s|cnss_sha256=b082d4e0848dd4e355d13ba0bcdaaccbb8001ca7e692b5658601532f135866d0\n' \
    "$expected_boot" | tee "$log_dir/summary.log"
printf 'mem_sleep=%s|mce_autosuspend_policy=%s|display=%s\n' \
    "$(cat "$mem_sleep")" "$old_policy" "$old_display" | tee -a "$log_dir/summary.log"
printf 'rpmsg_pcie_drv_edges=%s|dt2w_enabled=%s|goodix_touch_irq=%s\n' \
    "$(rpmsg_count)" "$(cat "$touch")" "$(touch_irqs)" | tee -a "$log_dir/summary.log"
test "$(rpmsg_count)" -ge 1
remoteproc_snapshot > "$log_dir/remoteproc.before"
printf 'wlan0_before=%s|frequency=%s|rx_tx=%s\n' \
    "$wifi_bssid" "$wifi_frequency" "$(wifi_counters)" | tee -a "$log_dir/summary.log"
dmesg | tail -80 > "$log_dir/dmesg.before"

trace_mount=$log_dir/tracefs
trace_base=
trace_mounted=
group=marble_suspend_$$
instance=
event_file=
probes=
armed_alarm=
mem_sleep_changed=
lock=/run/marble-suspend.lock
mkdir -m 0700 "$lock"

clear_alarm()
{
    if [ -n "$armed_alarm" ] && [ "$(cat "$rtc/wakealarm")" = "$armed_alarm" ]; then
        printf '0\n' > "$rtc/wakealarm" || return
    fi
    armed_alarm=
}

cleanup()
{
    if [ -n "$instance" ] && [ -d "$instance" ]; then
        printf '0\n' > "$instance/tracing_on" 2>/dev/null || :
    fi
    if [ -n "$event_file" ]; then
        for name in $probes; do
            printf '%s\n' "-:$group/$name" >> "$event_file" 2>/dev/null || :
        done
    fi
    if [ -n "$instance" ] && [ -d "$instance" ]; then rmdir "$instance" 2>/dev/null || :; fi
    clear_alarm 2>/dev/null || :
    if [ -n "$mem_sleep_changed" ]; then printf '%s\n' "$old_mem_sleep" > "$mem_sleep" 2>/dev/null || :; fi
    if [ "$old_display" = on ] || [ "$old_display" = dim ]; then
        mce req_display_state_on >/dev/null 2>&1 || :
    fi
    if [ -n "$trace_mounted" ]; then
        umount "$trace_mount" 2>/dev/null || :
        rmdir "$trace_mount" 2>/dev/null || :
    fi
    rmdir "$lock" 2>/dev/null || :
}
trap cleanup EXIT
trap 'exit 1' INT TERM

if [ -d /sys/kernel/tracing/instances ] && [ -w /sys/kernel/tracing/kprobe_events ]; then
    trace_base=/sys/kernel/tracing
elif [ -d /sys/kernel/debug/tracing/instances ] && [ -w /sys/kernel/debug/tracing/kprobe_events ]; then
    trace_base=/sys/kernel/debug/tracing
else
    mkdir "$trace_mount"
    mount -t tracefs tracefs "$trace_mount"
    trace_base=$trace_mount
    trace_mounted=1
fi
test -d "$trace_base/instances" -a -w "$trace_base/kprobe_events"
event_file=$trace_base/kprobe_events
instance=$trace_base/instances/$group
mkdir "$instance"

add_probe()
{
    probe_name=$1
    definition=$2
    if ! printf '%s\n' "$definition" >> "$event_file"; then
        printf 'marble_suspend=blocked|reason=kprobe-registration-failed|name=%s\n' \
            "$probe_name" >&2
        exit 1
    fi
    probes="$probes $probe_name"
    printf 'marble_suspend_kprobe=armed|name=%s\n' "$probe_name" | tee -a "$log_dir/summary.log"
}

add_return()
{
    probe_name=$1
    location=$2
    add_probe "$probe_name" "r:$group/$probe_name $location ret=\$retval:s32"
}

printf '0\n' > "$instance/tracing_on"
printf 'mono\n' > "$instance/trace_clock"
add_probe drv_disconnected "p:$group/drv_disconnected cnss2:cnss_pci_suspend+0x190"
add_probe host_callback_error "p:$group/host_callback_error cnss2:cnss_pci_suspend+0x150"
add_probe host_callback_result "p:$group/host_callback_result cnss2:cnss_pci_suspend+0xb0 ret=%x0:s32"
add_return cnss_suspend cnss2:cnss_pci_suspend
add_return cnss_suspend_bus cnss2:cnss_pci_suspend_bus
add_return cnss_set_mhi_state cnss2:cnss_pci_set_mhi_state
add_return cnss_set_pci_link cnss2:cnss_set_pci_link

optional_return()
{
    probe_name=$1
    location=$2
    if printf 'r:%s/%s %s ret=$retval:s32\n' "$group" "$probe_name" "$location" >> "$event_file"; then
        probes="$probes $probe_name"
        printf 'marble_suspend_kprobe=armed|name=%s\n' "$probe_name" | tee -a "$log_dir/summary.log"
    else
        printf 'marble_suspend_kprobe=unavailable|name=%s\n' "$probe_name" | tee -a "$log_dir/summary.log"
    fi
}

optional_entry()
{
    probe_name=$1
    location=$2
    if printf 'p:%s/%s %s\n' "$group" "$probe_name" "$location" >> "$event_file"; then
        probes="$probes $probe_name"
        printf 'marble_suspend_kprobe=armed|name=%s\n' "$probe_name" | tee -a "$log_dir/summary.log"
    else
        printf 'marble_suspend_kprobe=unavailable|name=%s\n' "$probe_name" | tee -a "$log_dir/summary.log"
    fi
}

optional_entry pcie_drv_connect_worker msm_pcie_drv_connect_worker
optional_return pcie_register_event msm_pcie_register_event
optional_entry cnss_drv_event_callback cnss2:cnss_pci_event_cb
optional_return pld_pcie_suspend qca_cld3_qca6490:pld_pcie_suspend
optional_return hif_pci_suspend qca_cld3_qca6490:hif_pci_suspend
optional_return hdd_suspend_wlan qca_cld3_qca6490:hdd_suspend_wlan

printf '1\n' > "$instance/events/$group/enable"

for run_mode in s2idle deep; do
    mem_sleep_changed=1
    case "$run_mode" in
        s2idle)
            printf 's2idle\n' > "$mem_sleep"
            grep -Fq '[s2idle]' "$mem_sleep"
            power_state=freeze ;;
        deep)
            printf 'deep\n' > "$mem_sleep"
            grep -Fq '[deep]' "$mem_sleep"
            power_state=mem ;;
    esac
    before_success=$(cat "$stats/success")
    before_rtc=$(rtc_irqs)
    before_touch=$(touch_irqs)
    test "$before_rtc" -ge 0 -a "$before_touch" -ge 0
    before_clock=$($clock)
    set -- $(wifi_counters)
    before_rx=$1
    before_tx=$2
    before_remoteproc=$log_dir/remoteproc.$run_mode.before
    after_remoteproc=$log_dir/remoteproc.$run_mode.after
    remoteproc_snapshot > "$before_remoteproc"
    now=$(cat "$rtc/since_epoch")
    case "$now" in *[!0-9]*|'') exit 1 ;; esac
    case "$(cat "$rtc/wakealarm")" in 0|'') ;; *) exit 1 ;; esac
    armed_alarm=$((now + 20))
    printf '%s\n' "$armed_alarm" > "$rtc/wakealarm"
    test "$(cat "$rtc/wakealarm")" = "$armed_alarm"
    printf '0\n' > "$instance/tracing_on"
    : > "$instance/trace"

    mce req_display_state_off >/dev/null
    rc=0
    if count=$(run_timeout 3 cat /sys/power/wakeup_count) &&
        [ -n "$count" ] &&
        printf '%s\n' "$count" > /sys/power/wakeup_count; then
        printf '1\n' > "$instance/tracing_on"
        if ! printf '%s\n' "$power_state" > "$state"; then rc=1; fi
        printf '0\n' > "$instance/tracing_on"
    else
        rc=1
    fi

    cat "$instance/trace" > "$log_dir/suspend.$run_mode.ftrace"
    after_success=$(cat "$stats/success")
    after_rtc=$(rtc_irqs)
    after_touch=$(touch_irqs)
    after_clock=$($clock)
    set -- $(wifi_snapshot)
    [ "$#" -eq 2 ]
    after_bssid=$1
    after_frequency=$2
    set -- $(wifi_counters)
    after_rx=$1
    after_tx=$2
    remoteproc_snapshot > "$after_remoteproc"
    clear_alarm
    cat "$stats/last_failed_dev" > "$log_dir/last_failed_dev.$run_mode"
    cat "$stats/last_failed_errno" > "$log_dir/last_failed_errno.$run_mode"
    cat "$stats/last_failed_step" > "$log_dir/last_failed_step.$run_mode"
    dmesg | tail -120 > "$log_dir/dmesg.$run_mode"
    cmp -s "$before_remoteproc" "$after_remoteproc"
    [ "$after_bssid" = "$wifi_bssid" ]
    [ "$after_frequency" -ge 5000 ] && [ "$after_frequency" -lt 5925 ] || exit 1
    [ "$after_rx" -ge "$before_rx" -a "$after_tx" -ge "$before_tx" ]
    test "$(cat "$usb")" = 0
    test "$(cat "$touch")" = 1
    rtc_delta=$((after_rtc - before_rtc))
    touch_delta=$((after_touch - before_touch))
    sleep_ms=$((after_clock - before_clock))
    success_delta=$((after_success - before_success))
    printf 'marble_suspend_result=%s|status=%s|success_delta=%s|rtc_irq_delta=%s|goodix_touch_irq_delta=%s|sleep_ms=%s|wifi=%s|frequency=%s\n' \
        "$run_mode" "$rc" "$success_delta" "$rtc_delta" "$touch_delta" "$sleep_ms" "$wifi_bssid" "$after_frequency" \
        | tee -a "$log_dir/summary.log"
    if grep -Fq ' drv_disconnected:' "$log_dir/suspend.$run_mode.ftrace"; then
        printf 'marble_suspend_branch=%s|cnss=drv-disconnected\n' "$run_mode" | tee -a "$log_dir/summary.log"
    fi
    if grep -Fq ' host_callback_error:' "$log_dir/suspend.$run_mode.ftrace"; then
        printf 'marble_suspend_branch=%s|cnss=host-driver-callback-error\n' "$run_mode" | tee -a "$log_dir/summary.log"
    fi
    if grep -Eq ' cnss_suspend_bus:.*ret=-11([[:space:]]|$)' "$log_dir/suspend.$run_mode.ftrace"; then
        printf 'marble_suspend_branch=%s|cnss=bus-suspend-eagain\n' "$run_mode" | tee -a "$log_dir/summary.log"
    fi
    test "$rc" -eq 0
    test "$success_delta" -eq 1
    test "$rtc_delta" -eq 1
    test "$sleep_ms" -ge 8000
    test "$(cat /proc/sys/kernel/random/boot_id)" = "$expected_boot"
done

printf '%s\n' "$old_mem_sleep" > "$mem_sleep"
mem_sleep_changed=
if [ "$old_display" = on ] || [ "$old_display" = dim ]; then mce req_display_state_on >/dev/null; fi
printf 'marble_suspend=ready|tests=2|modes=s2idle,deep|gesture=enabled|wifi=5ghz-same-bssid\n' \
    | tee -a "$log_dir/summary.log"
