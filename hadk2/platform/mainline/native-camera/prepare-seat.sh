#!/bin/sh
# Prepare the stock PAM seat for a verified physical camera trial.
set -eu
[ "$#" -eq 2 ] || exit 2
[ "$(cat /proc/sys/kernel/random/boot_id)" = "$1" ]
read -r run profile board < /marble-net/mainline-identity
[ "$run:$profile:$board" = "$2:physical:marble" ]
for target in / /run /home /var; do
    [ "$(findmnt -nr -o FSTYPE --target "$target")" = tmpfs ]
done
if ! getent passwd defaultuser >/dev/null; then
    groupadd -fg 100000 defaultuser
    useradd --uid 100000 --gid defaultuser --groups users --create-home --no-log-init --shell /bin/sh defaultuser
fi
[ "$(id -u defaultuser)" = 100000 ]
/marble-debug/audio-group
umask 077
bb=/marble-net/.watchdog/busybox
for target in / /usr /run /home /var; do
    [ "$(findmnt -nr -o FSTYPE --target "$target")" = tmpfs ]
done
[ "$(stat -c %a /)" = 755 ]
runuser -u nobody -- /usr/bin/env -i PATH=/bin:/usr/bin /usr/bin/true
printf '%s\n' 'marble_camera_root=ready|mode=0755|unprivileged_exec=yes'
[ "$(id -u defaultuser)" = 100000 ]
printf 'marble_camera_defaultuser_groups=%s\n' "$(id -nG defaultuser)"
id -nG defaultuser | grep -Eq '(^|[[:space:]])audio([[:space:]]|$)'
id -nG defaultuser | grep -Eq '(^|[[:space:]])users([[:space:]]|$)'
[ "$(getent passwd defaultuser | cut -d : -f6)" = /home/defaultuser ]
if [ ! -d /home/defaultuser ]; then
    install -d -m 0700 -o defaultuser -g "$(id -g defaultuser)" /home/defaultuser
fi
install -d -m 0755 /run/systemd /run/systemd/user /run/systemd/boot-status
if ! systemctl is-active --quiet user@100000.service; then
    install -d -m 0755 /run/systemd/system/user@100000.service.d
    cat >/run/systemd/user/marble-camera-app-session.target <<'UNIT'
[Unit]
Description=Marble RAM camera user session
Wants=dbus.socket
UNIT
    cat >/run/systemd/system/user@100000.service.d/91-marble-camera-app-session.conf <<'UNIT'
[Service]
TTYPath=
ExecStart=
ExecStart=/usr/lib/systemd/systemd --user --unit=marble-camera-app-session.target
UNIT
    chmod 0644 /run/systemd/user/marble-camera-app-session.target \
        /run/systemd/system/user@100000.service.d/91-marble-camera-app-session.conf
    systemctl daemon-reload
fi
"$bb" timeout 15 systemctl start dbus.socket systemd-logind.service systemd-user-sessions.service initial-bootstate.service
grep -Fxq 'BOOTSTATE=USER' /run/systemd/boot-status/bootstate
find_seat()
{
    loginctl list-sessions --no-legend --no-pager | awk '$2 == "100000" && $4 == "seat0" {print $1; exit}'
}
seat_session=$(find_seat)
if [ -z "$seat_session" ]; then
    set -- --setenv=XDG_SEAT=seat0 --setenv=XDG_SESSION_TYPE=wayland --setenv=XDG_SESSION_CLASS=user
    if [ -c /dev/tty7 ] && [ "$(loginctl show-seat seat0 -p CanTTY --value)" = yes ]; then
        set -- "$@" --setenv=XDG_VTNR=7 -p TTYPath=/dev/tty7
    fi
    systemd-run --no-block --unit=marble-camera-seat.service -p User=defaultuser -p PAMName=autologin \
        -p RuntimeMaxSec=1210 "$@" /usr/bin/sleep 1200
fi
for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do
    seat_session=$(find_seat)
    if [ -n "$seat_session" ] && loginctl show-session "$seat_session" -p State --value | grep -Eq '^(active|online)$'; then break; fi
    sleep 1
done
[ -n "$seat_session" ]
loginctl show-session "$seat_session" -p User -p Seat -p State -p Type -p Class
loginctl show-session "$seat_session" -p State --value | grep -Eq '^(active|online)$'
runtime=/run/user/100000
runuser -u defaultuser -- env XDG_RUNTIME_DIR="$runtime" "$bb" timeout 6 systemctl --user start dbus.socket
[ -S "$runtime/dbus/user_bus_socket" ]
runuser -u defaultuser -- env DBUS_SESSION_BUS_ADDRESS="unix:path=$runtime/dbus/user_bus_socket" \
    dbus-send --session --print-reply --reply-timeout=2000 --dest=org.freedesktop.DBus / org.freedesktop.DBus.GetId
printf '%s\n' 'marble_camera_real_seat=ready|seat=seat0|uid=100000|canonical-user-bus=yes'
seat=$(loginctl list-sessions --no-legend --no-pager | awk '$2 == "100000" && $4 == "seat0" {print $1; exit}')
[ -n "$seat" ]
[ "$(loginctl show-session "$seat" -p User --value)" = 100000 ]
[ "$(loginctl show-session "$seat" -p Seat --value)" = seat0 ]
if [ "$(loginctl show-session "$seat" -p Active --value)" != yes ]; then loginctl activate "$seat"; fi
for _ in 1 2 3 4 5 6 7; do
    if [ "$(loginctl show-session "$seat" -p Active --value)" = yes ]; then break; fi
    sleep 1
done
[ "$(loginctl show-session "$seat" -p Active --value)" = yes ]
loginctl show-session "$seat" -p Active -p State -p TTY
