#!/bin/sh
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
umask 077

if [ "$#" -lt 1 ] || [ "$#" -gt 2 ] || [ "$1" != --run ]; then
    echo "Usage: $0 --run [IPv4 ping target reachable on wlan0]" >&2
    exit 2
fi
[ "$(id -u)" = 0 ]
[ -z "${SSH_CONNECTION:-}${SSH_TTY:-}${SSH_CLIENT:-}" ] || {
    echo "Run from a handset-local root terminal." >&2; exit 2;
}

power=/sys/power
stats=$power/suspend_stats
rtc=/sys/class/rtc/rtc0
usb=/sys/class/power_supply/usb
role=/sys/class/usb_role/a600000.ssusb-role-switch/role
dwc=/sys/bus/platform/devices/a600000.dwc3/power/runtime_status
touch=/sys/class/touch/touch_dev/gesture_double_tap_enabled
boot_file=/proc/sys/kernel/random/boot_id
boot=$(cat "$boot_file")
release=5.10.245-gki-g992742f9cdcc
clock=$(dirname "$0")/boottime-minus-monotonic
policy=string:/system/osso/dsm/display/autosuspend_policy
export DBUS_SYSTEM_BUS_ADDRESS=unix:path=/run/dbus/system_bus_socket
mkdir -p /var/log/marble-suspend
logs=$(mktemp -d "/var/log/marble-suspend/$(date -u +%Y%m%dT%H%M%SZ).XXXXXX")

say() { printf '%s\n' "$*" | tee -a "$logs/summary.log"; }
block() { say "marble_suspend=blocked reason=$*"; exit 1; }
same_boot() { [ "$(cat "$boot_file")" = "$boot" ]; }
selected() { sed -n 's/.*\[\([^]]*\)\].*/\1/p' "$power/mem_sleep"; }
mce() {
    method=$1
    shift
    dbus-send --system --reply-timeout=2000 --print-reply --dest=com.nokia.mce \
        /com/nokia/mce/request "com.nokia.mce.request.$method" "$@"
}
display() { mce get_display_status | awk -F'"' '/string/ {print $2; exit}'; }
wait_display() {
    wanted=$1
    for _second in 1 2 3 4 5; do
        [ "$(display)" = "$wanted" ] && return 0
        sleep 1
    done
    return 1
}
unplugged() {
    [ "$(cat "$usb/online")" = 0 ] && [ -r "$role" ] && [ -r "$dwc" ] || return 1
    if [ -r "$usb/present" ]; then [ "$(cat "$usb/present")" = 0 ] || return 1; fi
    case "$(cat "$role")" in
        none) ;;
        device) [ "$(cat "$dwc")" = suspended ] || return 1 ;;
        *) return 1 ;;
    esac
    for node in /sys/class/udc/*/state; do
        [ -r "$node" ] || continue
        case "$(cat "$node")" in 'not attached'|suspended) ;; *) return 1 ;; esac
    done
}
wifi_link() {
    iw dev wlan0 link | awk '
        /Connected to/ {addr=$3}
        /freq:/ {freq=$2}
        END {if (addr && freq >= 5000 && freq < 5925) print addr, freq}'
}
wifi_ping() { ping -I wlan0 -c 2 -W 2 "$target"; }
irq_total() {
    awk -v re="$1" '
        tolower($NF) ~ re {
            for (i = 2; i < NF && $i ~ /^[0-9]+$/; ++i) n += $i
            found = 1
        }
        END {print found ? n + 0 : -1}' /proc/interrupts
}
rtc_irqs() { irq_total '^pm8xxx_rtc_alarm$'; }
touch_irqs() { irq_total '^goodix(_ts|_berlin|_ts_irq)?$|^goodix[-_]berlin([-_]ts)?$'; }
empty_alarm() { case "$(cat "$rtc/wakealarm")" in ''|0) return 0 ;; *) return 1 ;; esac; }
clear_alarm() {
    if [ -n "$armed" ] && [ "$(cat "$rtc/wakealarm")" = "$armed" ]; then
        printf '0\n' > "$rtc/wakealarm" || return 1
    fi
    armed=
}
remoteproc() {
    for node in /sys/class/remoteproc/remoteproc*; do
        [ -r "$node/name" ] && [ -r "$node/state" ] || continue
        printf '%s %s\n' "$(cat "$node/name")" "$(cat "$node/state")"
    done
}

[ "$(uname -r)" = "$release" ] || block kernel
grep -Fxq ID=sailfishos /etc/sailfish-release || block os
grep -Fxq VERSION_ID=5.3.0.22 /etc/sailfish-release || block os-version
[ -x "$clock" ] || block clock-helper
for tool in awk dbus-send dmesg flock ip iw mount ping umount; do
    command -v "$tool" >/dev/null || block "missing-$tool"
done
exec 8>/run/lock/marble-suspend-install.lock
flock -n -s 8 || block installing
exec 9>/run/lock/marble-suspend.lock
flock -n -x 9 || block lock
unplugged || block usb-attached-or-role-active
[ -r "$rtc/since_epoch" ] && [ -w "$rtc/wakealarm" ] || block rtc
[ "$(cat "$rtc/device/power/wakeup")" = enabled ] || block rtc-wakeup-disabled
empty_alarm || block rtc-occupied
[ "$(rtc_irqs)" -ge 0 ] || block rtc-alarm-irq
[ "$(cat "$touch")" = 1 ] && [ "$(touch_irqs)" -ge 0 ] || block goodix-gesture-or-irq
[ -r "$stats/success" ] || block pm-stats
for mode in s2idle deep; do grep -qw "$mode" "$power/mem_sleep" || block "mode-$mode"; done
for state in freeze mem; do grep -qw "$state" "$power/state" || block "state-$state"; done
old_mode=$(selected)
case "$old_mode" in s2idle|shallow|deep) ;; *) block mem-sleep ;; esac
old_display=$(display)
case "$old_display" in on|off|dim) ;; *) block mce-display ;; esac
autosuspend=$(mce get_config "$policy" | awk '/variant/ {print $NF; exit}')
[ "$autosuspend" = 1 ] && [ ! -e "$power/autosleep" ] || block unexpected-mce-policy-or-autosleep
for device in cnss2 qca_cld3_qca6490; do
    [ -d "/sys/module/$device" ] || block "module-$device"
done
module_dir=/lib/modules/$release/extra/marble
cnss_suspend=cnss2:cnss_pci_suspend.9f656bfb3aa7c2ec7f0d4f968bb4e97b
cnss_hash=b082d4e0848dd4e355d13ba0bcdaaccbb8001ca7e692b5658601532f135866d0
printf '%s  %s\n' "$cnss_hash" "$module_dir/cnss2.ko" | sha256sum -c - > "$logs/cnss.sha256" ||
    block cnss-build-for-offset-probes
# Match the loaded module as well as the on-disk object before using offsets.
note=/sys/module/cnss2/notes/.note.gnu.build-id
[ -r "$note" ] || block cnss-loaded-build-id
loaded_id=$(od -An -tx1 -v -j 16 "$note" | tr -d '[:space:]')
[ "$loaded_id" = d30d44399f3f1b26b54bb4e65d96c1cdce7235bd ] || block cnss-loaded-build-id-mismatch
cld_hash=b3ef9b4c5aecbec269b08b2b45fcaffc51c9b414352eb4218453cc466c8cbd1d
printf '%s  %s\n' "$cld_hash" "$module_dir/qca_cld3_qca6490.ko" | sha256sum -c - > "$logs/cld.sha256" ||
    block cld-cfi-build
note=/sys/module/qca_cld3_qca6490/notes/.note.gnu.build-id
[ -r "$note" ] || block cld-loaded-build-id
loaded_id=$(od -An -tx1 -v -j 16 "$note" | tr -d '[:space:]')
[ "$loaded_id" = e0d96def8e9b877acde3fd532b4d2402525f7683 ] || block cld-loaded-build-id-mismatch
target=${2:-$(ip -4 route show default dev wlan0 | awk '$2 == "via" {print $3; exit}')}
printf '%s\n' "$target" | awk -F. 'NF!=4 {exit 1} {for (i=1;i<=4;i++) if ($i !~ /^[0-9]+$/ || $i>255) exit 1}' ||
    block invalid-or-missing-ipv4-target
baseline=$(wifi_link)
if [ -z "$baseline" ] || ! wifi_ping > "$logs/ping.preflight" 2>&1; then block wifi-baseline; fi
cat /proc/interrupts > "$logs/interrupts.before"
dmesg > "$logs/dmesg.before"
iw phy "$(iw dev wlan0 info | awk '$1=="wiphy" {print "phy"$2;exit}')" wowlan show > "$logs/wowlan.before" 2>&1 || :
find /sys/bus/rpmsg/devices -maxdepth 1 -name '*pcie_drv*' > "$logs/pcie-drv.before"
for node in /sys/bus/pci/devices/0000:00:00.0 /sys/bus/pci/devices/0000:01:00.0; do
    for attr in power/control power/runtime_status power/wakeup; do
        if [ -r "$node/$attr" ]; then printf '%s %s\n' "$node/$attr" "$(cat "$node/$attr")"; fi
    done
done > "$logs/pci.before"
say "marble_suspend=running boot_id=$boot mem_sleep=$old_mode wifi=$baseline target=$target logs=$logs"

group=marble_suspend_$$
tracing='' events='' instance='' probes='' mounted='' listener='' armed=''
# shellcheck disable=SC2329
cleanup() {
    status=$?
    trap - EXIT HUP INT TERM
    if [ -n "$listener" ]; then
        kill "$listener" 2>/dev/null || :
        wait "$listener" 2>/dev/null || :
    fi
    if [ -n "$instance" ] && [ -d "$instance" ]; then
        printf '0\n' > "$instance/tracing_on" || status=1
        if [ -e "$instance/events/$group/enable" ]; then
            printf '0\n' > "$instance/events/$group/enable" || status=1
        fi
        for name in $probes; do
            printf '%s\n' "-:$group/$name" >> "$events" || status=1
        done
        rmdir "$instance" || status=1
    fi
    clear_alarm || status=1
    printf '%s\n' "$old_mode" > "$power/mem_sleep" || status=1
    case "$old_display" in
        on|dim) mce req_display_state_on >/dev/null || status=1 ;;
        off) mce req_display_state_off >/dev/null || status=1 ;;
    esac
    if [ -n "$mounted" ]; then
        umount "$mounted" && rmdir "$mounted" || status=1
    fi
    same_boot || status=1
    say "marble_suspend_exit=$status boot_id=$(cat "$boot_file") logs=$logs"
    exit "$status"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

for candidate in /sys/kernel/tracing /sys/kernel/debug/tracing; do
    if [ -d "$candidate/instances" ] && [ -w "$candidate/kprobe_events" ]; then
        tracing=$candidate
        break
    fi
done
if [ -z "$tracing" ]; then
    tracing=$logs/tracefs
    mkdir "$tracing"
    mount -t tracefs tracefs "$tracing" || block tracefs
    mounted=$tracing
fi
events=$tracing/kprobe_events
mkdir "$tracing/instances/$group" || block trace-instance
instance=$tracing/instances/$group
printf '0\n' > "$instance/tracing_on"
printf '64\n' > "$instance/buffer_size_kb"
probe() {
    type=$1 name=$2 location=$3 argument=${4:-}
    if { printf '%s:%s/%s %s %s\n' "$type" "$group" "$name" "$location" "$argument" >> "$events"; } \
        2>> "$logs/probe-errors"; then
        probes="$probes $name"
        printf '%s %s\n' "$name" "$location" >> "$logs/probes"
    else
        say "probe_unavailable=$name symbol=$location"
        return 1
    fi
}
# The tracefs parser expands $retval at runtime.
# shellcheck disable=SC2016
ret() { probe r "$1" "$2" 'ret=$retval:s32'; }
probe p drv_disconnected "$cnss_suspend+0x190" || block drv-branch-probe
probe p host_callback_error "$cnss_suspend+0x150" || block host-branch-probe
probe p host_callback_result "$cnss_suspend+0xb0" 'ret=%x0:s32' || block host-result-probe
ret cnss_suspend "$cnss_suspend" || block cnss-return-probe
ret cnss_suspend_bus cnss2:cnss_pci_suspend_bus || block bus-return-probe
ret cnss_set_mhi_state cnss2:cnss_pci_set_mhi_state || :
ret cnss_set_pci_link cnss2:cnss_set_pci_link || :
ret cnss_suspend_noirq cnss2:cnss_pci_suspend_noirq.9f656bfb3aa7c2ec7f0d4f968bb4e97b || :
probe p drv_connect_worker msm_pcie_drv_connect_worker || :
probe p cnss_drv_event cnss2:cnss_pci_event_cb.0e75c0580fcda25f676e5135aef44b88 || :
ret pcie_register_event msm_pcie_register_event || :
ret cld_pld_suspend qca_cld3_qca6490:pld_pcie_suspend || :
ret cld_hdd_pld_suspend qca_cld3_qca6490:wlan_hdd_pld_suspend || :
ret cld_hdd_bus_suspend qca_cld3_qca6490:wlan_hdd_bus_suspend || :
ret cld_hdd_wiphy_suspend qca_cld3_qca6490:wlan_hdd_cfg80211_suspend_wlan || :
ret cld_hdd_suspend_wlan qca_cld3_qca6490:hdd_suspend_wlan || :
ret cld_hif_pci_suspend qca_cld3_qca6490:hif_pci_bus_suspend || :
ret cld_pld_suspend_noirq qca_cld3_qca6490:pld_pcie_suspend_noirq || :
probe p system_wake_irq pm_system_irq_wakeup 'irq=%x0:u32' || block wake-irq-probe
printf '1\n' > "$instance/events/$group/enable"
for event in suspend_resume device_pm_callback_end; do
    trace_enable=$instance/events/power/$event/enable
    if [ -w "$trace_enable" ]; then printf '1\n' > "$trace_enable"; fi
done

# A blocking wakeup_count read must finish while the RTC is still in the future.
read_count() (
    cat "$power/wakeup_count" &
    reader=$!
    (
        sleep 3 &
        timer=$!
        trap 'kill "$timer" 2>/dev/null || :; wait "$timer" 2>/dev/null || :; exit 0' TERM
        wait "$timer" && kill -KILL "$reader" 2>/dev/null || :
    ) </dev/null >/dev/null &
    watchdog=$!
    rc=0
    wait "$reader" || rc=$?
    kill "$watchdog" 2>/dev/null || :
    wait "$watchdog" 2>/dev/null || :
    exit "$rc"
)

trial() {
    trial_name=$1 trial_mode=$2 requested_state=$3 wake=$4
    log=$logs/$trial_name
    mkdir "$log" || return 1
    same_boot && unplugged && empty_alarm && [ "$(cat "$touch")" = 1 ] || return 1
    [ "$(wifi_link)" = "$baseline" ] || return 1
    remoteproc > "$log/remoteproc.before"
    # iw flushes each event, including reconnects to the same BSSID.
    iw event -t 8>&- 9>&- > "$log/iw-events" 2>&1 &
    listener=$!
    if [ "$wake" = Goodix ]; then
        say "For $trial_name, double-tap the dark screen once after about 5 seconds. RTC fallback is 20 seconds."
    else
        say "Keep the screen untouched for $trial_name. RTC wake is armed for 20 seconds."
    fi
    mce req_display_state_off >/dev/null && wait_display off || return 1
    sleep 1
    kill -0 "$listener" 2>/dev/null && unplugged && empty_alarm || return 1
    printf '%s\n' "$trial_mode" > "$power/mem_sleep" && [ "$(selected)" = "$trial_mode" ] || return 1
    before_ok=$(cat "$stats/success") && before_rtc=$(rtc_irqs) && before_touch=$(touch_irqs) || return 1
    [ "$before_rtc" -ge 0 ] && [ "$before_touch" -ge 0 ] || return 1
    : > "$instance/trace" || return 1
    now=$(cat "$rtc/since_epoch") || return 1
    planned=$((now + 20))
    printf '%s\n' "$planned" > "$rtc/wakealarm" || return 1
    armed=$planned
    [ "$(cat "$rtc/wakealarm")" = "$armed" ] || return 1
    # Make the output and trace ready before the final event-count handshake.
    before_clock=$("$clock") || return 1
    printf '1\n' > "$instance/tracing_on" || return 1

    rt=0
    if count=$(read_count) && [ -n "$count" ] && unplugged &&
        [ "$((armed - $(cat "$rtc/since_epoch")))" -ge 12 ] &&
        printf '%s\n' "$count" > "$power/wakeup_count"; then
        printf '%s\n' "$requested_state" 2>"$log/state.stderr" > "$power/state" || rt=$?
    else
        rt=1
        echo wakeup-count-handshake-failed > "$log/state.stderr"
    fi
    printf '0\n' > "$instance/tracing_on" || return 1
    after_clock=$("$clock") || return 1
    rtc_elapsed=$(($(cat "$rtc/since_epoch") - now))
    after_rtc=$(rtc_irqs)
    after_touch=$(touch_irqs)
    after_ok=$(cat "$stats/success")
    clear_alarm || return 1
    cat "$instance/trace" > "$log/ftrace" || return 1
    if [ -s "$tracing/kprobe_profile" ]; then
        awk -v g="$group/" 'index($1,g)==1' "$tracing/kprobe_profile" > "$log/kprobe-profile" || :
    fi
    wake_irq=$(sed -n 's/.*system_wake_irq:.* irq=\([0-9][0-9]*\).*/\1/p' "$log/ftrace" | head -1)
    for field in fail last_failed_dev last_failed_errno last_failed_step; do
        if [ -r "$stats/$field" ]; then printf '%s=%s\n' "$field" "$(cat "$stats/$field")"; fi
    done > "$log/suspend_stats"
    cat /proc/interrupts > "$log/interrupts.after"
    dmesg > "$log/dmesg.after"
    remoteproc > "$log/remoteproc.after"
    after_link=$(wifi_link)
    ping_ok=0
    wifi_ping > "$log/ping.after" 2>&1 && ping_ok=1
    # Give nl80211 a chance to deliver queued disconnect notifications.
    sleep 1
    listener_ok=0
    kill -0 "$listener" 2>/dev/null && listener_ok=1
    kill "$listener" 2>/dev/null || :
    wait "$listener" 2>/dev/null || :
    listener=
    link_event=0
    if grep -Ei 'wlan0.*(disconnected|deauth|disassoc|connected to|roamed)' "$log/iw-events"; then
        link_event=1
    fi
    success_delta=$((after_ok - before_ok))
    rtc_delta=$((after_rtc - before_rtc))
    touch_delta=$((after_touch - before_touch))
    sleep_ms=$((after_clock - before_clock))
    say "trial=$trial_name status=$rt success_delta=$success_delta rtc_irq_delta=$rtc_delta goodix_irq_delta=$touch_delta clock_delta_ms=$sleep_ms rtc_elapsed=$rtc_elapsed wake_irq=${wake_irq:-unknown} wifi_ping=$ping_ok wifi_link_event=$link_event wifi=$after_link"
    grep -E '(drv_disconnected|host_callback_error|host_callback_result|cnss_suspend|cld_).*:' "$log/ftrace" |
        tee "$log/branch-results" || :
    same_boot && unplugged && [ "$rt" -eq 0 ] && [ "$success_delta" -eq 1 ] &&
        [ "$after_link" = "$baseline" ] && [ "$(wifi_link)" = "$baseline" ] &&
        [ "$ping_ok" -eq 1 ] && [ "$listener_ok" -eq 1 ] && [ "$link_event" -eq 0 ] &&
        cmp -s "$log/remoteproc.before" "$log/remoteproc.after" || return 1
    if [ "$wake" = RTC ]; then
        [ "$rtc_delta" -eq 1 ] && [ "$rtc_elapsed" -ge 18 ] || return 1
        if [ "$trial_mode" = deep ]; then [ "$sleep_ms" -ge 8000 ] || return 1; fi
    else
        case "$wake_irq" in ''|*[!0-9]*) return 1 ;; esac
        awk -v n="$wake_irq:" '$1==n && tolower($NF) ~ /^goodix([_-]|$)/ {ok=1} END {exit !ok}' \
            "$log/interrupts.after" &&
            [ "$rtc_delta" -eq 0 ] && [ "$touch_delta" -gt 0 ] && [ "$rtc_elapsed" -ge 1 ] &&
            wait_display on || return 1
        if [ "$trial_mode" = deep ]; then [ "$sleep_ms" -ge 1000 ] || return 1; fi
    fi
}

end_trial()
{
    if [ -n "$listener" ]; then
        kill "$listener" 2>/dev/null || :
        wait "$listener" 2>/dev/null || :
        listener=
    fi
    clear_alarm || block rtc-cleanup
}

result=0
s2idle_rtc=0 deep_rtc=0
for test_case in freeze:s2idle:freeze mem-s2idle:s2idle:mem mem-deep:deep:mem; do
    IFS=: read -r name mode state <<EOF_CASE
$test_case
EOF_CASE
    if trial "$name" "$mode" "$state" RTC; then
        say "trial=$name result=pass"
        case "$mode" in s2idle) s2idle_rtc=1 ;; deep) deep_rtc=1 ;; esac
    else
        say "trial=$name result=fail"
        result=1
    fi
    end_trial
done
for mode in s2idle deep; do
    case "$mode" in s2idle) rtc_ok=$s2idle_rtc ;; deep) rtc_ok=$deep_rtc ;; esac
    name=goodix-$mode
    if [ "$rtc_ok" -ne 1 ]; then
        say "trial=$name result=skipped reason=rtc-mode-unproven"
        result=1
    elif trial "$name" "$mode" mem Goodix; then
        say "trial=$name result=pass"
    else
        say "trial=$name result=fail"
        result=1
    fi
    end_trial
done
exit "$result"
