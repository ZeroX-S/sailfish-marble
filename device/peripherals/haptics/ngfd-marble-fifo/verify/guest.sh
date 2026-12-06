#!/bin/sh
set -eu
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
tool=/usr/bin/marble-haptics-verify
capture=/test/uinput-capture
event=/dev/input/marble-haptics
step=mounts

finish() {
    rc=$?
    trap - EXIT
    if [ "$rc" -ne 0 ]; then
        printf 'marble_haptics_qemu=failed|step=%s|rc=%s\n' "$step" "$rc"
    fi
    for name in ngfd profiled udev fifo constant; do
        log=/run/haptics-test/$name.log
        if [ "$rc" -ne 0 ] && [ -f "$log" ]; then tail -80 "$log"; fi
    done
    sync
    "$capture" --poweroff
}
trap finish EXIT
mount -t proc proc /proc
mount -t sysfs sysfs /sys
grep -q ' /dev devtmpfs ' /proc/mounts || mount -t devtmpfs devtmpfs /dev
mount -t tmpfs tmpfs /run
mkdir -p /run/haptics-test/user /run/dbus
chown defaultuser:defaultuser /run/haptics-test/user
chmod 0700 /run/haptics-test/user
mount -t devpts devpts /dev/pts 2>/dev/null || :
export XDG_RUNTIME_DIR=/run/haptics-test/user
export DBUS_SESSION_BUS_ADDRESS=unix:path=$XDG_RUNTIME_DIR/bus

step=identity
cat /etc/sailfish-release
rpm -q ngfd glibc glib2 adaptation-marble-haptics
uname -a
id defaultuser
grep -q '^VERSION_ID=5.3.0.22$' /etc/sailfish-release
[ "$(uname -r)" = 5.10.245-gki-g992742f9cdcc ]

step=install
sha256sum /usr/lib64/libEGL* /usr/lib64/libGLESv2* > /run/haptics-test/graphics.sha256
/test/bundle/install.sh apply
/test/bundle/install.sh apply
step=production_module
modprobe qcom-hv-haptics
grep '^qcom_hv_haptics ' /proc/modules
awk '$1=="qcom_hv_haptics" {print "kernel_dependency_state", $0}' /proc/modules
test -d /sys/module/qcom_hv_haptics
rmmod qcom_hv_haptics
test ! -d /sys/module/qcom_hv_haptics
echo production_module_load_unload=passed

step=services
[ -s /etc/machine-id ] || dbus-uuidgen > /etc/machine-id
dbus-daemon --system
"$capture" --user dbus-daemon --session --address="$DBUS_SESSION_BUS_ADDRESS" --fork
"$capture" --user /usr/bin/profiled > /run/haptics-test/profiled.log 2>&1 &
/usr/lib/systemd/systemd-udevd > /run/haptics-test/udev.log 2>&1 &
for attempt in $(seq 1 30); do
    [ ! -S /run/udev/control ] || break
    sleep .1
done
udevadm control --reload --timeout=2
wait_bus() {
    bus=$1 name=$2
    for attempt in $(seq 1 40); do
        if dbus-send "--$bus" --print-reply --reply-timeout=200 --dest=org.freedesktop.DBus \
            /org/freedesktop/DBus org.freedesktop.DBus.NameHasOwner "string:$name" |
                grep -q 'boolean true'; then
            return 0
        fi
        sleep .1
    done
    return 1
}
# The session bus belongs to defaultuser, so query with that identity.
for attempt in $(seq 1 30); do
    if "$capture" --user dbus-send --session --print-reply --reply-timeout=250 \
        --dest=org.freedesktop.DBus /org/freedesktop/DBus org.freedesktop.DBus.NameHasOwner \
        string:com.nokia.profiled | grep -q 'boolean true'; then
        break
    fi
    sleep .1
done
[ "$attempt" -lt 30 ]

step=fifo_setup
insmod /test/uinput-marble-test.ko
"$capture" fifo > /run/haptics-test/fifo.log 2>&1 &
fifo_pid=$!
for attempt in $(seq 1 40); do
    [ ! -e "$event" ] || break
    udevadm trigger --action=add --subsystem-match=input
    sleep .1
done
udevadm settle --timeout=10
if [ ! -c "$event" ]; then
    ls -l /dev/input /sys/class/input /run/udev || :
    for node in /sys/class/input/event*; do
        udevadm test "$node" 2>&1 | tail -100
    done
    exit 1
fi
device=$(readlink -f "$event")
udevadm test "/sys/class/input/${device##*/}" 2>&1 | grep -E "(99-marble-haptics-fifo|rules.d|MODE 0660|OWNER 100000)" | tail -15 || :
stat -c 'evdev_permission mode=%a uid=%u gid=%g path=%n' "$device"
[ "$(stat -c '%a:%u:%g' "$device")" = '660:100000:100000' ]
cat /sys/class/qcom-haptics/lra_frequency_hz

# The ledger checks each pulse's type, durations, order and full cleanup.
wait_erases() {
    local log=$1 count=$2 attempt current
    for attempt in $(seq 1 40); do
        current=$(grep -c '^capture_erase ' "$log" || :)
        if [ "$current" -eq "$count" ]; then
            return 0
        fi
        [ "$current" -lt "$count" ] || return 1
        sleep .05
    done
    return 1
}

step=direct
"$capture" --user "$tool" --direct
wait_erases /run/haptics-test/fifo.log 8

step=ngfd
# Use the installed release daemon and plugin path, stock profiles and event definitions.
set -a
. /etc/sysconfig/ngfd
set +a
# The guest has no desktop compositor or PulseAudio user service.
"$capture" --user /usr/bin/ngfd -vvvv > /run/haptics-test/ngfd.log 2>&1 &
ngfd_pid=$!
wait_bus system com.nokia.NonGraphicFeedback1.Backend
awk '/^(Uid|Gid|Groups):/ {print "ngfd_identity", $0}' "/proc/$ngfd_pid/status"
[ "$(awk '/^Uid:/ {print $2}' "/proc/$ngfd_pid/status")" = 100000 ]

check_event() {
    local label=$1 count=$2 before
    shift 2
    before=$(grep -c '^capture_erase ' /run/haptics-test/fifo.log || :)
    "$capture" --user "$tool" --ngfd "$label" "$@"
    wait_erases /run/haptics-test/fifo.log "$((before + count))"
    printf 'verified_event name=%s pulses=%s\n' "$label" "$count"
}

step=ngfd_dispatch
check_event touch 1
check_event keyboard 1
check_event feedback_press_weak 1
check_event keyboard_letter 1
check_event feedback_drag_drop_out_of_zone 2
check_event marble_haptics_double_click 2
check_event sms 2
check_event chat 2
check_event email 2
check_event calendar 2
check_event notification 2
check_event marble_haptics_300ms 3
check_event ringtone 2 325
check_event alarm 1 25
check_event incoming_call 1 25

step=combined_cli
before=$(grep -c '^capture_erase ' /run/haptics-test/fifo.log || :)
"$capture" --user "$tool"
wait_erases /run/haptics-test/fifo.log "$((before + 21))"
echo combined_cli_suite=passed

step=call_answer
call_state() {
    dbus-send --system --type=signal /com/nokia/mce/signal         com.nokia.mce.signal.sig_call_state_ind "string:$1" string:normal
}
call_state ringing
before=$(grep -c '^capture_play ' /run/haptics-test/fifo.log || :)
"$capture" --user "$tool" --ngfd incoming_call &
request_pid=$!
for attempt in $(seq 1 25); do
    current=$(grep -c '^capture_play ' /run/haptics-test/fifo.log || :)
    [ "$current" -eq "$before" ] || break
    sleep .01
done
[ "$current" -eq "$((before + 1))" ]
call_state active
wait "$request_pid"
wait_erases /run/haptics-test/fifo.log "$((before + 1))"
awk -v pulse="n=$((before + 1))" '
    $3 == pulse && $1 == "capture_play" {start=substr($4,3)}
    $3 == pulse && $1 == "capture_stop" {stop=substr($4,3)}
    END {
        printf "ngfd_call_answer_on_time_ms=%.1f\n", 1000*(stop-start)
        exit !(start && stop > start && stop-start < 0.060)
    }' /run/haptics-test/fifo.log
call_state none
echo ngfd_call_answer_cancel=passed

step=calibration
param=/sys/module/uinput_marble_test/parameters/test_f0
echo 0 > "$param"
check_event touch 1
echo 1832 > "$param"
check_event touch 1
echo 1200 > "$param"
check_event touch 1
echo 2600 > "$param"
check_event touch 1
echo 1718 > "$param"

step=ngfd_stress
before_fds=$(ls "/proc/$ngfd_pid/fd" | wc -l)
before_erases=$(grep -c '^capture_erase ' /run/haptics-test/fifo.log)
"$capture" --user "$tool" --stress
sleep .4
after_fds=$(ls "/proc/$ngfd_pid/fd" | wc -l)
after_erases=$(grep -c '^capture_erase ' /run/haptics-test/fifo.log)
[ "$before_fds" -eq "$after_fds" ]
[ "$((after_erases - before_erases))" -ge 5 ]
check_event touch 1
printf 'stress_fds_before=%s after=%s pulse_delta=%s\n' "$before_fds" "$after_fds" "$((after_erases - before_erases))"

step=fallback
kill -TERM "$fifo_pid"
wait "$fifo_pid"
cat /run/haptics-test/fifo.log
rmmod uinput_marble_test
"$capture" constant > /run/haptics-test/constant.log 2>&1 &
constant_pid=$!
for attempt in $(seq 1 40); do
    generic_sys=$(grep -l -x marble-test-generic-constant /sys/class/input/event*/device/name || :)
    [ -z "$generic_sys" ] || break
    sleep .1
done
generic_event=$(basename "$(dirname "$(dirname "$generic_sys")")")
[ -c "/dev/input/$generic_event" ]
chown defaultuser:input "/dev/input/$generic_event"
chmod 0660 "/dev/input/$generic_event"
# The request discovers the replacement after evdev reports device removal.
"$capture" --user "$tool" --ngfd touch
wait_erases /run/haptics-test/constant.log 1
kill -TERM "$ngfd_pid" "$constant_pid"
wait "$ngfd_pid"
wait "$constant_pid"
cat /run/haptics-test/constant.log

step=kernel_logs
capture_count=$(grep -c '^capture_upload mode=fifo ' /run/haptics-test/fifo.log)
payload_count=$(dmesg | grep -c 'marble_fifo_payload slot=')
[ "$capture_count" -eq "$payload_count" ]
dmesg | grep 'marble_fifo_payload'
dmesg | grep -q 'marble_fifo_payload .* f0=1700 '
dmesg | grep -q 'marble_fifo_payload .* f0=1832 '
dmesg | grep -q 'marble_fifo_payload .* f0=1500 '
dmesg | grep -q 'marble_fifo_payload .* f0=2000 '
if dmesg | grep -Ei 'marble_fifo_payload rejected|CFI failure|Kernel panic|Oops:|BUG:|WARNING: CPU|disagrees about version|Unknown symbol|version magic'; then
    exit 1
fi

step=rollback
/test/bundle/install.sh rollback
/test/bundle/install.sh rollback
[ ! -e "$tool" ]
sha256sum -c /run/haptics-test/graphics.sha256
echo MARBLE_HAPTICS_FIX_QEMU_PASS
