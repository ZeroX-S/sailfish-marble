#!/bin/sh
# Check a stock desktop launch boundary in the Marble RAM boot.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
umask 077

fail()
{
    printf 'marble_sailjail=blocked|reason=%s\n' "$1" >&2
    exit 1
}

check_exec_file()
{
    executable=$1
    package=$2
    if [ ! -x "$executable" ] || [ -L "$executable" ]; then
        printf 'marble_sailjail_exec_file=blocked|path=%s|reason=stock-file-missing\n' "$executable"
        return 1
    fi
    record=$(rpm -q --dump "$package" | awk -v path="$executable" '
        $1 == path { digest = $4; mode = $5; owner = $6; group = $7; matches++ }
        END { if (matches == 1) print digest, mode, owner, group }
    ')
    read -r expected_hash expected_mode expected_owner expected_group <<EOF
$record
EOF
    metadata=$(stat -c '%a %U %G' "$executable")
    if [ -z "$expected_hash" ] || [ "$metadata" != "${expected_mode#010} $expected_owner $expected_group" ] ||
        ! printf '%s  %s\n' "$expected_hash" "$executable" | sha256sum -c >/dev/null; then
        printf 'marble_sailjail_exec_file=blocked|path=%s|reason=rpm-file-metadata\n' "$executable"
        return 1
    fi
    if ! options=$(findmnt -nr -o OPTIONS --target "$executable"); then
        printf 'marble_sailjail_exec_file=blocked|path=%s|reason=mount-unavailable\n' "$executable"
        return 1
    fi
    case ",$options," in
        *,nosuid,*) printf 'marble_sailjail_exec_file=blocked|path=%s|reason=nosuid\n' "$executable"; return 1 ;;
        *,noexec,*) printf 'marble_sailjail_exec_file=blocked|path=%s|reason=noexec\n' "$executable"; return 1 ;;
    esac
    printf 'marble_sailjail_exec_file=eligible|path=%s|mode=%s|owner=%s|group=%s\n' \
        "$executable" "${expected_mode#010}" "$expected_owner" "$expected_group"
}

check_exec_policy()
{
    result=0
    check_exec_file /usr/bin/sailjail sailjail || result=1
    check_exec_file /usr/bin/firejail firejail || result=1
    [ "$result" -eq 0 ] || return 1
    printf '%s\n' 'marble_sailjail_exec_policy=eligible|scope=rpm-metadata-and-mount'
}

app=jolla-calculator
case "$#:${1:-}" in
    0:|1:--exec-policy) ;;
    1:--camera) app=jolla-camera ;;
    *) printf 'Usage: %s [--exec-policy | --camera]\n' "$0" >&2; exit 2 ;;
esac
[ "$(id -u)" = 0 ] && [ "$(uname -r)" = 7.2.8 ] || fail expected-mainline-ram
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release || fail unexpected-release
[ -f /run/marble-halium-dedicated-kernel ] && [ -r /marble-net/mainline-identity ] || fail expected-mainline-ram
read -r run_id profile board < /marble-net/mainline-identity
[ "$profile:$board" = physical:marble ] || fail unexpected-board
for target in / /home /run; do
    [ "$(findmnt -nr -o FSTYPE --target "$target")" = tmpfs ] || fail expected-tmpfs
done
boot_id=$(cat /proc/sys/kernel/random/boot_id)
if [ "${1:-}" = --exec-policy ]; then
    printf 'marble_sailjail_inventory|id=%s|boot_id=%s\n' "$run_id" "$boot_id"
    check_exec_policy
    exit
fi
logs=$(mktemp -d /run/marble-sailjail-check.XXXXXX)
printf 'marble_sailjail_inventory|id=%s|boot_id=%s|logs=%s\n' "$run_id" "$boot_id" "$logs"

desktop=/usr/share/applications/$app.desktop
[ -x "/usr/bin/$app" ] && [ -x /usr/bin/sailjail ] || fail stock-application-unavailable
if [ "$app" = jolla-camera ]; then
    exec_line='Exec=/usr/bin/invoker --type=silica-media,silica-qt5 -A -- /usr/bin/jolla-camera'
else
    exec_line="Exec=/usr/bin/sailjail -p $app.desktop /usr/bin/$app"
fi
grep -Fxq "$exec_line" "$desktop" || fail stock-desktop-exec-unavailable
export DBUS_SYSTEM_BUS_ADDRESS=unix:path=/run/dbus/system_bus_socket
[ -S /run/dbus/system_bus_socket ] || fail system-bus-unavailable
service=org.sailfishos.sailjaild1
owner=$(dbus-send --system --print-reply --reply-timeout=2000 --dest=org.freedesktop.DBus \
    / org.freedesktop.DBus.NameHasOwner "string:$service") || fail system-bus-query
printf '%s\n' "$owner" | grep -Fq 'boolean true' || fail sailjaild-not-running
rpc()
{
    dbus-send --system --print-reply --reply-timeout=3000 --dest="$service" \
        /org/sailfishos/sailjaild1 "$service.$1" "string:$app"
}
rpc GetAppInfo > "$logs/app.log" 2>&1 || fail app-not-recognized
grep -Eq 'variant[[:space:]]+string "Normal"' "$logs/app.log" || fail app-not-normal-sandbox
if ! rpc QueryLaunchPermissions > "$logs/permissions.log" 2>&1; then
    if grep -Fq 'Invalid user id: 4294967295' "$logs/permissions.log"; then
        fail no-active-sailjail-seat-user
    fi
    fail permission-query-failed
fi
printf 'marble_sailjail_permissions=granted|app=%s\n' "$app"

loginctl list-sessions --no-legend --no-pager > "$logs/sessions.log" 2>&1 || fail logind-session-list
awk '$4 == "seat0" {print $1}' "$logs/sessions.log" > "$logs/seat0-sessions.log"
uid=
while IFS= read -r session; do
    properties=$(loginctl show-session "$session" -p User -p Seat -p State -p Type --no-pager) || continue
    printf '%s\n' "$properties" >> "$logs/seat.log"
    printf '%s\n' "$properties" | grep -Eq '^State=(active|online)$' || continue
    uid=$(printf '%s\n' "$properties" | sed -n 's/^User=//p')
    break
done < "$logs/seat0-sessions.log"
case "$uid" in ''|0|*[!0-9]*) fail no-active-logind-seat0-user ;; esac
user=$(getent passwd "$uid" | cut -d : -f1)
[ -n "$user" ] || fail seat-user-not-found
runtime=/run/user/$uid
bus_path=$runtime/dbus/user_bus_socket
[ -S "$bus_path" ] || fail canonical-user-bus-missing
if [ "$app" = jolla-camera ]; then
    dbus-send --system --print-reply --reply-timeout=3000 --dest="$service" \
        /org/sailfishos/sailjaild1 "$service.GetGrantedPermissions" "uint32:$uid" "string:$app" \
        > "$logs/camera-grant.log" 2>&1 || fail camera-grant-query-failed
    grep -Fq 'string "Camera"' "$logs/camera-grant.log" || fail camera-permission-missing
fi
user_bus=unix:path=$bus_path
runuser -u "$user" -- env DBUS_SESSION_BUS_ADDRESS="$user_bus" \
    dbus-send --session --print-reply --reply-timeout=2000 --dest=org.freedesktop.DBus \
    / org.freedesktop.DBus.GetId > "$logs/user-bus.log" 2>&1 || fail canonical-user-bus-unreachable

busybox=/marble-net/.watchdog/busybox
[ -x "$busybox" ] || fail bounded-launch-tool-missing
runuser -u "$user" -- env XDG_RUNTIME_DIR="$runtime" DBUS_SESSION_BUS_ADDRESS="$user_bus" \
    "$busybox" timeout 8 /usr/bin/sailjail --dry-run --verbose --output=stdout \
    -p "$app.desktop" "/usr/bin/$app" > "$logs/dry-run.log" 2>&1 || fail stock-sailjail-dry-run
grep -Eq "^/usr/bin/firejail .* -- /usr/bin/$app$" "$logs/dry-run.log" || fail firejail-command-missing
printf 'marble_sailjail=ready|app=%s|uid=%s|seat=seat0|scope=permission-and-firejail-command\n' "$app" "$uid"
check_exec_policy || :
