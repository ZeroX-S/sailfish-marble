#!/bin/sh
set -eu

bb=/usr/local/libexec/marble-netboot/busybox
work=/run/marble-native-full
if [ -d /marble-net/www ]; then work=/marble-net; fi
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
"$bb" mkdir -p "$work/www"
base_only=0
if [ -e /etc/marble-native-base-only ]; then base_only=1; fi
session=
http=
compositor=
wlan=
haptics=
nfc_started=
sensors_start=
cleanup()
{
    if [ -n "$sensors_start" ]; then
        kill "$sensors_start" 2>/dev/null || :
        wait "$sensors_start" 2>/dev/null || :
        systemctl stop marble-native-sensors.service || :
    fi
    if [ -n "$nfc_started" ]; then systemctl stop marble-native-nfc.service || :; fi
    for pid in "$haptics" "$wlan" "$compositor" "$http" "$session"; do
        if [ -n "$pid" ]; then kill "$pid" 2>/dev/null || :; fi
    done
}
trap cleanup EXIT

start_sensors()
{
    if [ -n "$wlan" ]; then
        # Give WLAN firmware calibration time to complete before starting SLPI.
        for _ in $("$bb" seq 1 45); do
            if "$bb" grep -q '^marble_wlan_connman=ready|' "$work/www/native-wlan.log" ||
                    ! kill -0 "$wlan" 2>/dev/null; then break; fi
            "$bb" sleep 1
        done
        if kill -0 "$wlan" 2>/dev/null &&
                ! "$bb" grep -q '^marble_wlan_connman=ready|' "$work/www/native-wlan.log"; then
            printf 'marble_native_sensors=blocked|reason=wlan-initializing\n' >&2
            return 1
        fi
    fi
    systemctl start --no-block marble-native-sensors.service
}

IFS= read -r run_id < /etc/marble-native-run-id
IFS= read -r boot_id < /proc/sys/kernel/random/boot_id
. /etc/sailfish-release
publish_failed()
{
    "$bb" dmesg | "$bb" tail -n 160 > "$work/www/kernel.log"
    printf 'marble_native_full=failed|id=%s|boot_id=%s|reason=%s\n' \
        "$run_id" "$boot_id" "$1" > "$work/status"
    "$bb" mv "$work/status" "$work/www/status"
    "$bb" sleep 15
    exit 1
}
printf 'marble_native_full=starting|id=%s|boot_id=%s\n' "$run_id" "$boot_id" > "$work/www/status"
if [ "$work" != /marble-net ]; then
    "$bb" httpd -f -p 192.168.231.1:8081 -h "$work/www" &
    http=$!
fi
if [ -r /etc/dbus-1/system.d/90-marble-native.conf ]; then
    /usr/local/libexec/marble-sailfish-session --systemd-bus > "$work/session.log" 2>&1 &
else
    /usr/local/libexec/marble-sailfish-session > "$work/session.log" 2>&1 &
fi
session=$!

ready=0
for _ in 1 2 3 4 5 6 7 8 9 10 11 12; do
    if "$bb" grep -q '^sailfish_live_ready|' "$work/session.log"; then ready=1; break; fi
    kill -0 "$session" || break
    "$bb" sleep 1
done
if [ "$ready" = 1 ] && /bin/sh /usr/local/libexec/marble-native-identity > "$work/identity.log"; then
    if [ -x /usr/local/libexec/marble-native-hal-storage ]; then
        "$bb" timeout 12 /bin/sh /usr/local/libexec/marble-native-hal-storage > "$work/www/hal-storage.log" 2>&1 || :
    fi
    if [ -x /usr/local/libexec/marble-native-display-session ]; then
        "$bb" timeout 26 /bin/sh /usr/local/libexec/marble-native-display-session > "$work/www/hardware.log" 2>&1 || :
    fi
    if [ -x /usr/local/libexec/marble-native-gpu-probe ]; then
        "$bb" timeout 12 /bin/sh /usr/local/libexec/marble-native-gpu-probe > "$work/www/gpu.log" 2>&1 || :
    fi
    # Register CNSS for PCIe events before ADSP opens the pcie_drv channel.
    # The vendor controller does not replay an already delivered DRV connect event.
    if [ -x /usr/local/libexec/marble-native-wlan ]; then
        "$bb" timeout 15 /usr/local/libexec/marble-native-wlan --prepare > "$work/www/native-wlan-prepare.log" 2>&1 ||
            printf 'marble_wlan_prepare=failed|status=%s\n' "$?" >> "$work/www/native-wlan-prepare.log"
    fi
    if [ "$base_only" -eq 0 ] && [ -x /usr/local/libexec/marble-native-audio ]; then
        "$bb" timeout 15 /usr/local/libexec/marble-native-audio --prepare > "$work/www/native-audio.log" 2>&1 ||
            printf 'marble_native_audio=failed|stage=prepare|status=%s\n' "$?" >> "$work/www/native-audio.log"
    fi
    if [ -x /usr/local/libexec/marble-native-battery ]; then
        /usr/local/libexec/marble-native-battery > "$work/www/native-battery.log" 2>&1 ||
            printf 'marble_native_battery=failed|status=%s\n' "$?" >> "$work/www/native-battery.log"
    fi
    if [ "$base_only" -eq 0 ] && [ -x /usr/local/libexec/marble-native-haptics ]; then
        /usr/local/libexec/marble-native-haptics > "$work/www/native-haptics.log" 2>&1 &
        haptics=$!
    fi
    if [ "$base_only" -eq 0 ] && [ -x /usr/local/libexec/marble-native-nfc ]; then
        if "$bb" timeout 18 /usr/local/libexec/marble-native-nfc > "$work/www/native-nfc.log" 2>&1; then
            nfc_started=1
        else
            systemctl stop marble-native-nfc.service || :
            printf '%s\n' 'marble_native_nfc=failed|stage=start' >> "$work/www/native-nfc.log"
        fi
    fi
    if [ "$base_only" -eq 0 ] && [ -x /usr/local/libexec/marble-native-audio ]; then
        "$bb" timeout 8 /usr/local/libexec/marble-native-audio --status >> "$work/www/native-audio.log" 2>&1 ||
            printf 'marble_native_audio=failed|stage=status|status=%s\n' "$?" >> "$work/www/native-audio.log"
    fi
    if [ -x /usr/local/libexec/marble-native-compositor ]; then
        if [ -f /etc/marble-native-resident ]; then
            /bin/sh /usr/local/libexec/marble-native-compositor --resident > "$work/www/compositor.log" 2>&1 &
            compositor=$!
            for _ in $("$bb" seq 1 100); do
                if [ -f "$work/resident-ui-ready" ]; then break; fi
                kill -0 "$compositor" 2>/dev/null || publish_failed compositor-exited
                "$bb" sleep 1
            done
            [ -f "$work/resident-ui-ready" ] || publish_failed compositor-readiness-timeout
        else
            "$bb" timeout 95 /bin/sh /usr/local/libexec/marble-native-compositor > "$work/www/compositor.log" 2>&1 || :
        fi
    fi
    printf 'marble_native_full=ready|id=%s|pid1=systemd|boot_id=%s|release=%s|homescreen=1\n' \
        "$run_id" "$boot_id" "$VERSION_ID" > "$work/status"
else
    printf 'marble_native_full=failed|id=%s|boot_id=%s\n' "$run_id" "$boot_id" > "$work/status"
    "$bb" tail -n 32 "$work/session.log" >&2
    if [ -f "$work/identity.log" ]; then "$bb" cat "$work/identity.log" >&2; fi
fi
"$bb" cp "$work/session.log" "$work/www/session.log"
"$bb" dmesg | "$bb" tail -n 160 > "$work/www/kernel.log"
"$bb" mv "$work/status" "$work/www/status"
if [ -n "$compositor" ]; then
    receipt_url="http://192.168.231.2:18081/$run_id/keep"
    expected="$run_id|$boot_id"
    for _ in $("$bb" seq 1 30); do
        kill -0 "$compositor" "$session" 2>/dev/null || exit 1
        receipt=$("$bb" wget -q -T 1 -O - "$receipt_url") || receipt=
        if [ "$receipt" = "$expected" ]; then
            printf '%s\n' "$receipt" > "$work/session-kept"
            if [ -x /usr/local/libexec/marble-native-ssh ]; then
                systemctl start --no-block marble-native-ssh.service ||
                    printf '%s\n' 'marble_native_ssh=failed|reason=unit-start' > "$work/www/ssh.log"
            fi
            if [ -x /usr/local/libexec/marble-native-wlan ]; then
                /usr/local/libexec/marble-native-wlan > "$work/www/native-wlan.log" 2>&1 &
                wlan=$!
            fi
            if [ "$base_only" -eq 0 ] && [ -x /usr/local/libexec/marble-native-sensors ]; then
                start_sensors > "$work/www/native-sensors-start.log" 2>&1 &
                sensors_start=$!
            fi
            while kill -0 "$compositor" "$session" 2>/dev/null; do
                IFS='. ' read -r uptime _ < /proc/uptime
                printf 'marble_native_resident=ready|id=%s|boot_id=%s|uptime=%s\n' \
                    "$run_id" "$boot_id" "$uptime" > "$work/resident-status"
                "$bb" mv "$work/resident-status" "$work/www/resident-status"
                "$bb" sleep 2
            done
            for role in compositor session; do
                case "$role" in
                    compositor) pid=$compositor ;;
                    session) pid=$session ;;
                esac
                if ! kill -0 "$pid" 2>/dev/null; then
                    result=0
                    wait "$pid" || result=$?
                    printf 'marble_native_process=exited|role=%s|pid=%s|status=%s\n' "$role" "$pid" "$result"
                fi
            done > "$work/www/session-exit.log"
            "$bb" cp "$work/session.log" "$work/www/session.log"
            printf 'marble_native_resident=failed|id=%s|boot_id=%s|reason=session-exited\n' \
                "$run_id" "$boot_id" > "$work/resident-status"
            "$bb" mv "$work/resident-status" "$work/www/resident-status"
            exit 1
        fi
        "$bb" sleep 1
    done
fi
"$bb" sleep 12
exec "$bb" reboot -f
