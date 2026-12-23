#!/bin/sh
# One bounded stock Camera session on the real DSI panel, from the verified RAM root.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
umask 077

fail()
{
    printf 'marble_phone_camera=blocked|reason=%s\n' "$1" >&2
    exit 1
}

provider_mode=--native-camera
case "$#:${1:-}" in
    2:*) expected_boot=$1; inputs=$2; mode=run ;;
    3:--sensor-bars) expected_boot=$2; inputs=$3; mode=run; provider_mode=--native-camera-bars ;;
    5:--tap) expected_boot=$2; evidence=$3; tap_x=$4; tap_y=$5; mode=tap ;;
    *) printf 'Usage: %s [--sensor-bars] BOOT_ID TRIAL_DIR | --tap BOOT_ID EVIDENCE_DIR X Y\n' "$0" >&2; exit 2 ;;
esac
[ "$(id -u)" = 0 ] && [ "$(uname -r)" = 7.2.8 ] || fail kernel-identity
[ "$(cat /proc/sys/kernel/random/boot_id)" = "$expected_boot" ] || fail boot-identity
read -r run profile board < /marble-net/mainline-identity || fail ram-identity
case "$run" in ''|*[!a-f0-9]*) fail ram-identity ;; esac
[ "${#run}" -eq 16 ] && [ "$profile:$board" = physical:marble ] &&
    [ -f /marble-net/session-kept ] || fail ram-identity
for target in / /usr /etc /run /home; do
    [ "$(findmnt -nr -o FSTYPE --target "$target")" = tmpfs ] || fail target-not-ram
done
bb=/marble-net/.watchdog/busybox
app=/usr/bin/jolla-camera
export DBUS_SYSTEM_BUS_ADDRESS=unix:path=/run/dbus/system_bus_socket

system_call()
{
    dbus-send --system --print-reply --reply-timeout=2000 "$@"
}

display_call()
{
    system_call --dest=com.nokia.mce /com/nokia/mce/request "com.nokia.mce.request.$1"
}

top_camera()
{
    pid=$(system_call --dest=org.nemomobile.compositor / org.nemomobile.compositor.privateTopmostWindowProcessId |
        awk '$1 == "int32" { print $2 }')
    case "$pid" in ''|0|*[!0-9]*) return 1 ;; esac
    [ "$(readlink "/proc/$pid/exe" 2>/dev/null)" = "$app" ] || return 1
    printf '%s\n' "$pid"
}

if [ "$mode" = tap ]; then
    evidence=$(realpath "$evidence")
    case "$evidence" in /run/marble-phone-camera.??????) ;; *) fail evidence-path ;; esac
    [ "$(cat "$evidence/boot-id")" = "$expected_boot" ] || fail trial-identity
    [ "$(cat "$evidence/run-id")" = "$run" ] || fail trial-run
    [ "$(top_camera)" = "$(cat "$evidence/camera.pid")" ] || fail camera-not-foreground
    display_call req_display_state_on >/dev/null || fail display-wake
    for _ in 1 2 3; do
        if display_call get_display_status | grep -Fq 'string "on"'; then break; fi
        sleep 1
    done
    display_call get_display_status | grep -Fq 'string "on"' || fail display-not-on
    [ "$(top_camera)" = "$(cat "$evidence/camera.pid")" ] || fail camera-not-foreground
    read -r device < "$evidence/touch-device"
    case "$device" in /dev/input/event*) ;; *) fail touch-device ;; esac
    "$(cat "$evidence/injector")" "$device" "$tap_x" "$tap_y" | tee "$evidence/shutter-input.log"
    grep -Fq 'marble_evdev_injection=sent|' "$evidence/shutter-input.log" || fail input-not-delivered
    exit 0
fi

inputs=$(realpath "$inputs")
case "$inputs" in /run/marble-imx355-id.??????) ;; *) fail payload-path ;; esac
cd "$inputs"
sha256sum -c SHA256SUMS >/dev/null || fail payload-digest
grep -Fxq "boot_profile=$run" SOURCE || fail payload-boot-profile
graphics_inputs=$inputs/graphics
evidence=$(mktemp -d /run/marble-phone-camera.XXXXXX)
printf '%s\n' "$expected_boot" > "$evidence/boot-id"
printf '%s\n' "$run" > "$evidence/run-id"
printf 'marble_phone_camera_evidence=%s\n' "$evidence"
camera_unit=marble-phone-camera-app-${evidence##*.}.service
provider=
graphics_worker=
graphics=
app_requested=no
ofono_paused=no

cleanup()
{
    result=$?
    trap - EXIT
    if [ "$app_requested" = yes ]; then
        "$bb" timeout -k 2 12 systemctl stop "$camera_unit" || result=1
        if systemctl is-active --quiet "$camera_unit"; then fail camera-app-still-active; fi
    fi
    if [ -n "$provider" ]; then
        if [ -d /run/marble-native-camera ]; then : > /run/marble-native-camera/stop; fi
        wait "$provider" || result=1
        grep -Fq 'marble_imx355_id_cleanup=ready|' "$evidence/provider.log" || result=1
    fi
    if [ -n "$graphics" ]; then
        if [ -r "$graphics/lipstick.log" ]; then cp "$graphics/lipstick.log" "$evidence/lipstick.log" || result=1; fi
        graphics_unit=marble-phone-graphics-${graphics##*.}.service
        if systemctl is-active --quiet "$graphics_unit"; then
            "$bb" timeout -k 2 12 systemctl stop "$graphics_unit" || result=1
        fi
    fi
    if [ -n "$graphics_worker" ]; then wait "$graphics_worker" || :; fi
    if [ "$ofono_paused" = yes ]; then "$bb" timeout 12 systemctl start ofono.service || result=1; fi
    printf 'marble_phone_camera_cleanup|exit=%s|evidence=%s\n' "$result" "$evidence"
    exit "$result"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

(
    cd camera-rpms/rpms
    sha256sum -c ../SHA256SUMS.userland-rpms
    set --
    for package in ./*.rpm; do
        name=$(rpm -qp --qf '%{NAME}' "$package")
        format='%{NAME}\t%{ARCH}\t%{EPOCHNUM}\t%{VERSION}\t%{RELEASE}\n'
        expected=$(rpm -qp --qf "$format" "$package")
        if installed=$(rpm -q --qf "$format" "$name" 2>/dev/null); then
            [ "$installed" = "$expected" ] || exit 1
        else
            set -- "$@" "$package"
        fi
    done
    if [ "$#" -gt 0 ]; then
        rpm -i --test "$@"
        rpm -i "$@"
    fi
    rpm -V jolla-camera qt5-qtmultimedia-plugin-mediaservice-gstcamerabin
) > "$evidence/rpm.log" 2>&1 || fail camera-rpm-transaction
[ "$(findmnt -nr -o FSTYPE --target /etc/dconf/db)" = tmpfs ] || fail dconf-db-not-ram
(umask 022; dconf update) > "$evidence/dconf.log" 2>&1 || fail camera-dconf-defaults
for db in vendor vendor-variant nemo; do
    file=/etc/dconf/db/$db
    if [ -f "$file" ] && [ ! -L "$file" ]; then chmod 0644 "$file"; fi
done

if ! id defaultuser >/dev/null 2>&1; then
    groupadd -fg 100000 defaultuser
    useradd --uid 100000 --gid defaultuser --groups users,video --create-home --no-log-init --shell /bin/sh defaultuser
fi
[ "$(id -u defaultuser)" = 100000 ] || fail stock-seat-user
if ! id -nG defaultuser | grep -Eq '(^|[[:space:]])video([[:space:]]|$)'; then
    usermod -a -G video defaultuser
fi
sh "$inputs/prepare-seat.sh" "$expected_boot" "$run" > "$evidence/seat.log" 2>&1 || fail stock-seat
id -nG defaultuser | grep -Eq '(^|[[:space:]])video([[:space:]]|$)' || fail camera-user-video-group
"$bb" timeout 12 systemctl start sailjaild.service || fail camera-sailjail-daemon
resource_owner()
{
    system_call --dest=org.freedesktop.DBus /org/freedesktop/DBus org.freedesktop.DBus.NameHasOwner \
        string:org.maemo.resource.manager | grep -Fq 'boolean true'
}
if ! resource_owner; then
    if systemctl is-active --quiet ohmd.service; then fail ohm-active-without-resource-manager; fi
    policy=/etc/dbus-1/system.d/marble-ram-camera-resource.conf
    [ ! -e "$policy" ] || fail resource-policy-in-use
    install -m 0644 resource-manager.conf "$policy"
    system_call --dest=org.freedesktop.DBus /org/freedesktop/DBus org.freedesktop.DBus.ReloadConfig >/dev/null
fi
"$bb" timeout 12 systemctl start ohmd.service
for _ in 1 2 3 4 5; do
    if resource_owner; then break; fi
    sleep 1
done
resource_owner || fail camera-resource-manager
runtime=/run/user/100000
runuser -u defaultuser -- env XDG_RUNTIME_DIR="$runtime" DBUS_SESSION_BUS_ADDRESS="unix:path=$runtime/dbus/user_bus_socket" \
    "$bb" timeout 8 systemctl --user start --no-block ohm-session-agent.service || fail camera-session-agent

export MARBLE_PHONE_GRAPHICS_NO_SIM=1 MARBLE_PHONE_GRAPHICS_CLIENT_RENDERER=softpipe
sh "$graphics_inputs/prepare-display-r14.sh" "$graphics_inputs" > "$evidence/display-setup.log" 2>&1 || fail display-setup
if systemctl is-active --quiet ofono.service; then
    modems=$(system_call --dest=org.ofono / org.ofono.Manager.GetModems) || fail read-ofono-modems
    if printf '%s\n' "$modems" | grep -Fq 'object path'; then fail telephony-modem-in-use; fi
    ofono_paused=yes
    "$bb" timeout 12 systemctl stop ofono.service || fail pause-unused-ofono
fi
sh "$graphics_inputs/r14-private-gfx-stock-socket.sh" --run "$graphics_inputs/v9-private-renderer.tar.gz" 118 \
    "$graphics_inputs/evdev.ko" > "$evidence/graphics.log" 2>&1 &
graphics_worker=$!
for _ in $(seq 1 18); do
    graphics=$(sed -n 's/^marble_phone_graphics_log_dir=//p' "$evidence/graphics.log")
    if [ -n "$graphics" ] && [ -s "$graphics/result.log" ] && [ -S /run/display/wayland-0 ]; then break; fi
    if ! kill -0 "$graphics_worker" 2>/dev/null; then fail graphics-worker-exited; fi
    sleep 1
done
[ -n "$graphics" ] && [ -s "$graphics/result.log" ] || fail physical-graphics
lipstick=$(cat "$graphics/session/lipstick.pid")
[ "$(readlink "/proc/$lipstick/exe")" = /usr/bin/lipstick ] || fail compositor-identity
lip_bus=$(tr '\000' '\n' < "/proc/$lipstick/environ" | sed -n 's/^DBUS_SESSION_BUS_ADDRESS=//p')
[ -n "$lip_bus" ] || fail compositor-bus
save_screen()
{
    name=$1
    screen=$graphics/session/home/marble-camera-${evidence##*.}-$name.png
    runuser -u defaultuser -g privileged -- env DBUS_SESSION_BUS_ADDRESS="$lip_bus" gdbus call --session --timeout 3 \
        --dest org.nemomobile.lipstick --object-path /org/nemomobile/lipstick/screenshot \
        --method org.nemomobile.lipstick.saveScreenshot "$screen" >/dev/null || return 1
    for _ in 1 2 3 4; do [ ! -s "$screen" ] || break; sleep 1; done
    [ -s "$screen" ] && cp "$screen" "$evidence/$name.png"
}
touch=$(sed -n 's/.*|touch_device=\([^|]*\)|.*/\1/p' "$graphics/result.log")
case "$touch" in /dev/input/event*) ;; *) fail goodix-input-unavailable ;; esac
printf '%s\n' "$touch" > "$evidence/touch-device"
printf '%s\n' "$graphics_inputs/probe-mainline-goodix" > "$evidence/injector"
display_call req_display_state_on >/dev/null
save_screen desktop || fail desktop-screenshot

camera_service_since=$(date +%s)
sh "$inputs/probe-imx355-id.sh" "$expected_boot" "$run" "$provider_mode" 90 > "$evidence/provider.log" 2>&1 &
provider=$!
for _ in $(seq 1 18); do
    if grep -Fq 'marble_native_camera_stage=ready|' "$evidence/provider.log"; then break; fi
    if ! kill -0 "$provider" 2>/dev/null; then fail camera-provider-exited; fi
    sleep 1
done
grep -Fq 'marble_native_camera_stage=ready|' "$evidence/provider.log" || fail camera-provider

runuser -u defaultuser -- mkdir -p /home/defaultuser/Pictures/Camera
find /home/defaultuser/Pictures -type f -iname '*.jpg' -print > "$evidence/before-photos"
app_requested=yes
systemd-run --no-block --unit="$camera_unit" --property=KillMode=control-group --property=TimeoutStopSec=6s \
    --property="StandardOutput=file:$evidence/application.log" --property=StandardError=inherit \
    /bin/sh "$graphics_inputs/phone-sailjail-exec-scope.sh" --native-camera "$expected_boot" "$graphics/payload/marble-gpu/lib"
camera=
for _ in $(seq 1 18); do
    camera=$(top_camera) || camera=
    journalctl --no-pager -o cat -u marble-native-camera.service --since "@$camera_service_since" > "$evidence/camera-service.log"
    if [ -n "$camera" ] && grep -Fq 'Camera3 transport=shm' "$evidence/application.log" &&
        grep -Eq 'wl_surface.*attach\(wl_buffer' "$evidence/application.log" &&
        grep -Fq 'marble_native_camera_preview=ready|' "$evidence/camera-service.log"; then
        break
    fi
    if ! systemctl is-active --quiet "$camera_unit"; then fail camera-app-exited; fi
    sleep 1
done
[ -n "$camera" ] || fail camera-not-foreground
grep -Fq 'Camera3 transport=shm' "$evidence/application.log" || fail camera-preview-not-negotiated
grep -Eq 'wl_surface.*attach\(wl_buffer' "$evidence/application.log" || fail camera-pixels-not-submitted
grep -Eq '^Seccomp:[[:space:]]+2$' "/proc/$camera/status" || fail not-sandboxed
grep -Eq '^NoNewPrivs:[[:space:]]+1$' "/proc/$camera/status" || fail not-sandboxed
grep -Fq "marble_camera_grant=Camera|uid=100000|pid=$camera|launch=direct" "$evidence/camera-service.log" || fail camera-grant-not-observed
grep -Fq 'marble_native_camera_preview=ready|' "$evidence/camera-service.log" || fail native-preview-not-observed
printf '%s\n' "$camera" > "$evidence/camera.pid"

display_call req_display_state_on >/dev/null
if [ "$provider_mode" = --native-camera-bars ]; then
    grep -Fq 'marble_imx355_test_pattern=ready|' "$evidence/provider.log" || fail camera-test-pattern-not-observed
    sleep 2
fi
display_call get_display_status > "$evidence/display-status.log"
grep -Fq 'string "on"' "$evidence/display-status.log" || fail display-not-on
[ "$(top_camera)" = "$camera" ] || fail camera-left-foreground
save_screen preview || fail preview-screenshot
printf 'marble_phone_camera_preview=ready|boot_id=%s|pid=%s|evidence=%s\n' "$expected_boot" "$camera" "$evidence"

photo=
for _ in $(seq 1 36); do
    [ "$(top_camera)" = "$camera" ] || fail camera-left-foreground
    photo=$(find /home/defaultuser/Pictures -type f -iname '*.jpg' -print | awk -v old="$evidence/before-photos" '
        BEGIN { while ((getline path < old) > 0) seen[path]=1 }
        !($0 in seen) { print; exit }
    ')
    if [ -n "$photo" ] && "$inputs/verify-jpeg" "$photo" > "$evidence/jpeg.log" 2>&1; then break; fi
    photo=
    sleep 1
done
[ -n "$photo" ] || fail jpeg-not-saved
grep -Eq 'wl_touch[#@][0-9]+\.down\(' "$evidence/application.log" || fail shutter-touch-unobserved
sha256sum "$photo" > "$evidence/jpeg.sha256"
cat "$evidence/jpeg.log"
printf 'marble_phone_camera=ready|boot_id=%s|pid=%s|preview=displayed|jpeg=decoded|shutter=touch|sailjail=active\n' \
    "$expected_boot" "$camera"
