#!/bin/sh
# Execute on the phone through the pinned SSH session; never print credentials.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
umask 077
[ "$#" -ge 3 ] || exit 2
boot=$1 run=$2 mode=$3
bb=/marble-net/.watchdog/busybox
runtime=/run/marble-halium-wlan-station
tech_path=/net/connman/technology/wifi
fail() { printf 'marble_wifi_probe=blocked|mode=%s|reason=%s\n' "$mode" "$1" >&2; exit 1; }
[ "$(id -u)" = 0 ] && [ "$(cat /proc/sys/kernel/random/boot_id)" = "$boot" ] || fail identity
[ "$(cat /marble-net/mainline-identity)" = "$run physical marble" ] || fail board
[ -f /run/marble-halium-dedicated-kernel ] && [ -s /marble-net/sidecar-root ] || fail private-root
grep -Fxq ID=sailfishos /etc/os-release || fail os
case "$mode" in check|connected|cold-off|ui-suite|ui-off|ui-on) ;; *) exit 2 ;; esac
call() { "$bb" timeout -k 1 5 gdbus call --system --dest "$@"; }
tech() { call net.connman --object-path "$tech_path" --method net.connman.Technology.GetProperties; }
property() { sed -n "s/.*'$1': <\([^>]*\)>.*/\1/p"; }
off_state()
{
    value=$(tech)
    [ "$(printf '%s\n' "$value" | property Powered)" = false ] || return 1
    [ "$(printf '%s\n' "$value" | property Connected)" = false ] || return 1
    [ "$(cat /sys/class/net/wlan0/phy80211/rfkill*/soft)" = 1 ] || return 1
    [ -z "$(ip -o -4 address show dev wlan0 scope global)" ] || return 1
    iw dev wlan0 link | grep -Fxq 'Not connected.'
}
connected_state()
{
    value=$(tech)
    [ "$(printf '%s\n' "$value" | property Powered)" = true ] || return 1
    [ "$(printf '%s\n' "$value" | property Connected)" = true ] || return 1
    [ "$(cat /sys/class/net/wlan0/phy80211/rfkill*/soft)" = 0 ] || return 1
    [ -n "$(ip -o -4 address show dev wlan0 scope global)" ] || return 1
    iw dev wlan0 link | grep -q '^Connected to ' || return 1
    ip -4 route get 1.1.1.1 | grep -q ' dev wlan0 '
}
https()
{
    response=$("$bb" timeout -k 1 19 curl -4 --noproxy '*' --fail --connect-timeout 6 --max-time 16 \
        --silent --show-error --output /dev/null --write-out '%{http_code}|remote=%{remote_ip}' https://example.org/)
    case "$response" in 200\|*) ;; *) fail https ;; esac
    printf 'marble_wifi_https=ready|family=ipv4|code=%s|route=wlan0\n' "$response"
}
for unit in marble-halium-persistent-core.service marble-halium-wlan-station.service connman.service; do
    systemctl is-active --quiet "$unit" || fail "$unit"
    [ "$(systemctl show -p Result --value "$unit")" = success ] || fail unit-result
done
package=$(rpm -q adaptation-marble-halium-wlan-station)
case "$package" in adaptation-marble-halium-wlan-station-0.2-*.aarch64) ;; *) fail package ;; esac
rpm -V adaptation-marble-halium-wlan-station || fail rpm-verification
grep -Fq "marble_wifi_control=ready|boot_id=$boot|" "$runtime/proof" || fail backend-proof
[ "$(cat "$runtime/boot-id")" = "$boot" ] || fail backend-boot
[ ! -e /sys/class/net/halium0 ] || fail legacy-forwarding
hal=0 supplicant=0 native=0
for file in /proc/[0-9]*/exe; do
    exe=$(readlink "$file" 2>/dev/null || :)
    case "$exe" in
        /vendor/bin/hw/android.hardware.wifi@1.0-service) role=hal; hal=$((hal + 1)) ;;
        /dev/marble-wifi-control/wpa_supplicant) role=supplicant; supplicant=$((supplicant + 1)); supplicant_pid=${file%/exe}; supplicant_pid=${supplicant_pid#/proc/} ;;
        /usr/sbin/wpa_supplicant) native=$((native + 1)); continue ;;
        *) continue ;;
    esac
    pid=${file%/exe}; pid=${pid#/proc/}
    credentials=$(awk '/^Uid:/ {u=$2} /^Gid:/ {g=$2} /^CapEff:/ {c=$2} /^NoNewPrivs:/ {n=$2} /^Seccomp:/ {s=$2} END {print u ":" g ":" c ":" n ":" s}' "/proc/$pid/status")
    [ "$credentials" = 1010:1010:0000000000003000:1:2 ] || fail service-credentials
    [ "$(readlink "/proc/$pid/ns/net")" = "$(readlink /proc/1/ns/net)" ] || fail network-namespace
    printf 'marble_wifi_process=ready|role=%s|pid=%s|uid=1010|cap=3000|nnp=1|seccomp=2|netns=host\n' "$role" "$pid"
done
[ "$hal:$supplicant:$native" = 1:1:0 ] || fail process-count
dbus_pid=$(call org.freedesktop.DBus --object-path /org/freedesktop/DBus \
    --method org.freedesktop.DBus.GetConnectionUnixProcessID fi.w1.wpa_supplicant1 | sed -n 's/(uint32 \([0-9]*\),)/\1/p')
[ "$dbus_pid" = "$supplicant_pid" ] || fail supplicant-dbus-owner
list_status=0
interfaces=$("$bb" timeout -k 1 8 lxc-attach -n android --clear-env -- /system/bin/lshal list -i 2>/dev/null) || list_status=$?
# Android lshal reports EX_OSFILE when other HAL PIDs cannot be resolved in
# its /proc view. Require both Wi-Fi registrations even in that case.
case "$list_status" in 0|72) ;; *) fail hidl-list-command ;; esac
for interface in android.hardware.wifi@1.5::IWifi/default android.hardware.wifi.supplicant@1.4::ISupplicant/default; do
    printf '%s\n' "$interfaces" | grep -Fxq "$interface" || fail hidl-registration
done
unset interfaces
printf 'marble_wifi_hidl=ready|wifi=1.5|supplicant=1.4|list_exit=%s\n' "$list_status"
printf 'marble_wifi_backend=ready|boot_id=%s|package=%s|mac=%s\n' "$boot" "$package" "$(cat /sys/class/net/wlan0/address)"
case "$mode" in
    check) ;;
    connected) connected_state || fail connectivity; https ;;
    cold-off)
        off_state || fail cold-off-state
        # Early boot journal messages may precede journald. The unit must still
        # belong to the initial startup, with no automatic restart recorded.
        started=$(systemctl show -p ExecMainStartTimestampMonotonic --value marble-halium-wlan-station.service)
        case "$started" in ''|*[!0-9]*) fail service-start-time ;; esac
        [ "$started" -gt 0 ] && [ "$started" -lt 60000000 ] || fail late-service-start
        [ "$(systemctl show -p NRestarts --value marble-halium-wlan-station.service)" = 0 ] || fail service-restarted
        if grep -Fq 'marble_wifi_hidl_start|' "$runtime/controller.log"; then fail transient-hal-start; fi
        ;;
    ui-suite|ui-off|ui-on)
        [ "$#" = 6 ] || exit 2
        service=$4 touch=$5 touch_sha=$6
        case "$service" in /net/connman/service/wifi_*_managed_psk) ;; *) fail saved-service ;; esac
        printf '%s  %s\n' "$touch_sha" "$touch" | sha256sum -c - || fail touch-digest
        grep -Fxq 'Goodix Berlin Capacitive TouchScreen' /sys/class/input/event2/device/name || fail input-device
        [ "$(busctl --timeout=3 get-property org.nemomobile.devicelock /devicelock org.nemomobile.devicelock.DeviceLock Enabled)" = 'b false' ] || fail device-lock
        initial_power=true
        if [ "$mode" = ui-on ]; then
            initial_power=false
            off_state || fail initial-off-state
        else
            connected_state || fail initial-connectivity
        fi
        saved=$(call net.connman --object-path "$service" --method net.connman.Service.GetProperties)
        [ "$(printf '%s\n' "$saved" | property AutoConnect)" = true ] || fail initial-autoconnect
        unset saved
        user_runtime=/run/user/100000
        usercall() { runuser -u defaultuser -- env XDG_RUNTIME_DIR="$user_runtime" DBUS_SESSION_BUS_ADDRESS="unix:path=$user_runtime/dbus/user_bus_socket" "$@"; }
        ownerctl() { runuser -u defaultuser -g privileged -- env XDG_RUNTIME_DIR="$user_runtime" DBUS_SESSION_BUS_ADDRESS="unix:path=$user_runtime/dbus/user_bus_socket" "$@"; }
        original=$(usercall dconf read /lipstick/orientationLock)
        logs=$(mktemp -d /run/marble-wifi-ui.XXXXXXXX)
        monitor=
        cleanup()
        {
            result=$?
            trap - EXIT HUP INT TERM
            if [ -n "$monitor" ]; then kill "$monitor" 2>/dev/null || :; wait "$monitor" 2>/dev/null || :; fi
            if [ "$result" != 0 ]; then
                call net.connman --object-path "$service" --method net.connman.Service.SetProperty AutoConnect '<true>' >/dev/null || :
                current_power=$(tech | property Powered)
                if [ "$current_power" != "$initial_power" ]; then
                    call net.connman --object-path "$tech_path" --method net.connman.Technology.SetProperty Powered "<$initial_power>" >/dev/null || :
                fi
            fi
            if [ "$(usercall dconf read /lipstick/orientationLock)" = "'portrait'" ]; then
                if [ -z "$original" ]; then usercall dconf reset /lipstick/orientationLock || result=1
                else usercall dconf write /lipstick/orientationLock "$original" || result=1; fi
            fi
            rm -f -- "$logs"/*.log
            rmdir "$logs" || result=1
            printf 'marble_wifi_ui_cleanup=done|orientation=restored|status=%s\n' "$result"
            exit "$result"
        }
        trap cleanup EXIT
        trap 'exit 1' HUP INT TERM
        usercall dconf write /lipstick/orientationLock "'portrait'"
        wake() {
            dbus-send --system --print-reply --reply-timeout=2000 --dest=com.nokia.mce /com/nokia/mce/request com.nokia.mce.request.req_display_state_on >/dev/null
        }
        wake
        dbus-send --system --print-reply --reply-timeout=2000 --dest=com.nokia.mce /com/nokia/mce/request com.nokia.mce.request.req_tklock_mode_change string:unlocked >/dev/null
        grep -Fxq 'Exec=invoker --single-instance --type=silica-qt5 /usr/bin/jolla-settings' /usr/share/applications/jolla-settings.desktop || fail settings-desktop
        if ! pidof jolla-settings >/dev/null; then
            usercall env WAYLAND_DISPLAY=../../display/wayland-0 QT_QPA_PLATFORM=wayland EGL_PLATFORM=wayland \
                invoker --single-instance --type=silica-qt5 /usr/bin/jolla-settings >"$logs/settings.log" 2>&1 </dev/null &
        fi
        for _ in $(seq 1 15); do
            pid=$(pidof jolla-settings || :)
            [ -z "$pid" ] || break
            sleep 0.5
        done
        [ -n "$pid" ] || fail settings-process
        ownerctl gdbus call --session --timeout 3 --dest org.nemomobile.lipstick --object-path /WindowModel \
            --method local.Lipstick.WindowModel.raiseProcessWindow /usr/bin/jolla-settings >/dev/null
        ownerctl gdbus call --session --timeout 4 --dest com.jolla.settings --object-path /com/jolla/settings/ui \
            --method com.jolla.settings.ui.showPage system_settings/connectivity/wlan >/dev/null
        foreground() {
            top=$(dbus-send --system --print-reply --reply-timeout=2000 --dest=org.nemomobile.compositor / \
                org.nemomobile.compositor.privateTopmostWindowProcessId | awk '$1=="int32" {print $2}')
            [ "$top" = "$pid" ] && [ "$(pidof jolla-settings)" = "$pid" ]
        }
        sleep 1
        actions='off on reconnect'
        case "$mode" in ui-off) actions=off ;; ui-on) actions=on ;; esac
        for action in $actions; do
            wake
            foreground || fail settings-foreground
            if [ "$action" = reconnect ]; then
                # Setup only: the real saved-network row must turn AutoConnect back on.
                call net.connman --object-path "$service" --method net.connman.Service.SetProperty AutoConnect '<false>' >/dev/null
                for _ in $(seq 1 20); do
                    [ -n "$(ip -o -4 address show dev wlan0 scope global)" ] || break
                    sleep 0.25
                done
                [ -z "$(ip -o -4 address show dev wlan0 scope global)" ] || fail reconnect-setup
                path=$service interface=net.connman.Service key=AutoConnect expected=true y=138
            else
                path=$tech_path interface=net.connman.Technology key=Powered y=63
                if [ "$action" = off ]; then expected=false; else expected=true; fi
            fi
            "$bb" timeout -k 1 8 dbus-monitor --system \
                "type='method_call',interface='$interface',member='SetProperty',path='$path',arg0='$key'" >"$logs/$action.log" 2>&1 &
            monitor=$!
            sleep 0.25
            "$touch" /dev/input/event2 500 "$y" 500 "$y"
            for _ in $(seq 1 60); do
                if [ "$action" = off ]; then off_state && break
                else connected_state && break; fi
                sleep 0.5
            done
            wait "$monitor" || :
            monitor=
            sender=$(awk -v value="$expected" '
                /member=SetProperty/ {s=$0; sub(/^.*sender=/,"",s); sub(/ .*/,"",s)}
                $1=="variant" && $2=="boolean" && $3==value {answer=s}
                END {print answer}' "$logs/$action.log")
            [ -n "$sender" ] || fail ui-method-not-observed
            sender_pid=$(call org.freedesktop.DBus --object-path /org/freedesktop/DBus \
                --method org.freedesktop.DBus.GetConnectionUnixProcessID "$sender" | sed -n 's/(uint32 \([0-9]*\),)/\1/p')
            [ "$sender_pid" = "$pid" ] || fail ui-method-origin
            cat "$logs/$action.log"
            if [ "$action" = off ]; then off_state || fail ui-off-state
            else connected_state || fail ui-online-state; https; fi
            if [ "$action" = reconnect ]; then
                saved=$(call net.connman --object-path "$service" --method net.connman.Service.GetProperties)
                [ "$(printf '%s\n' "$saved" | property AutoConnect)" = true ] || fail ui-autoconnect
                unset saved
            fi
            printf 'marble_wifi_ui_action=ready|action=%s|pid=%s|sender=%s|input=goodix-event2\n' "$action" "$pid" "$sender"
        done
        ;;
esac
printf 'marble_wifi_probe=ready|mode=%s|boot_id=%s|backend=android-hidl-dbus\n' "$mode" "$boot"
