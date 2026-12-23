#!/bin/sh
set -eu

case "$#:${1:-}" in 0:) managed_bus=0 ;; 1:--systemd-bus) managed_bus=1 ;; *) exit 2;; esac
export PATH=/usr/bin:/bin:/usr/sbin:/sbin HOME=/root
. /etc/sailfish-release
expected_release=5.1.0.11
if [ -r /etc/marble-native-runtime-version ]; then
    IFS= read -r expected_release < /etc/marble-native-runtime-version
fi
[ "$ID:$VERSION_ID" = "sailfishos:$expected_release" ]
test -x /usr/libexec/sailfish-homescreen-services
mkdir -p /run/marble-user /run/dbus
chown 100000:100000 /run/marble-user
chmod 0700 /run/marble-user
if [ -x /usr/local/libexec/marble-native-lipstick ]; then
    # Sailjail resolves the foreground seat when its daemon starts.
    mkdir -p /run/systemd/seats /run/systemd/sessions
    printf '%s\n' SESSIONS=marble UIDS=100000 ACTIVE=marble ACTIVE_UID=100000 CAN_GRAPHICAL=1 \
        > /run/systemd/seats/seat0
    printf '%s\n' ACTIVE=1 STATE=active UID=100000 USER=defaultuser SEAT=seat0 TYPE=wayland CLASS=user \
        > /run/systemd/sessions/marble
    # Sailjail finds the permission prompt over the standard user bus path.
    if [ ! -d /run/user ]; then
        mkdir -m 0755 /run/user
    fi
    if [ ! -e /run/user/100000 ]; then
        ln -s /run/marble-user /run/user/100000
    fi
    mkdir -p /run/user/100000/dbus
    chown 100000:100000 /run/user/100000/dbus
    prompt_bus=/run/user/100000/dbus/user_bus_socket
    if [ ! -e "$prompt_bus" ] && [ ! -L "$prompt_bus" ]; then
        ln -s /run/marble-user/session-bus "$prompt_bus"
    fi
    if [ -x /usr/bin/sailjaild ]; then
        # Sailjail runs as root and asks the user's windowprompt for consent.
        mkdir -p /etc/dbus-1/session.d
        cat > /etc/dbus-1/session.d/90-marble-sailjail-prompt.conf <<'EOF'
<busconfig>
  <policy context="default">
    <allow user="root"/>
  </policy>
  <policy user="root">
    <deny own="*"/>
    <deny send_destination="*"/>
    <allow send_destination="org.freedesktop.DBus"/>
    <allow send_destination="com.jolla.windowprompt"/>
  </policy>
</busconfig>
EOF
    fi
fi
export XDG_RUNTIME_DIR=/run/marble-user
export DBUS_SESSION_BUS_ADDRESS=unix:path=/run/marble-user/session-bus
export DBUS_SYSTEM_BUS_ADDRESS=unix:path=/run/dbus/system_bus_socket
run_as=/usr/local/libexec/run-as-sailfish
if [ "$managed_bus" -eq 1 ]; then
    mkdir -p /var
    if [ ! -e /var/run ] && [ ! -L /var/run ]; then ln -s ../run /var/run; fi
    if [ ! -s /etc/machine-id ]; then dbus-uuidgen --ensure=/etc/machine-id; fi
    systemctl start dbus.service
    system_bus=$(systemctl show --property=MainPID --value dbus.service)
    test "$system_bus" -gt 0
    printf 'marble_system_bus=ready|mode=systemd|pid=%s\n' "$system_bus"
else
    dbus-uuidgen > /etc/machine-id
    cat > /run/marble-system-bus.conf <<'EOF'
<busconfig>
  <type>system</type>
  <listen>unix:path=/run/dbus/system_bus_socket</listen>
  <policy context="default">
    <allow user="root"/>
    <allow user="defaultuser"/>
    <allow send_destination="*"/>
    <allow receive_sender="*"/>
    <allow own="*"/>
  </policy>
</busconfig>
EOF
    if [ -x /usr/local/libexec/marble-native-nfc ]; then
        sed -i '/<allow user="defaultuser"\/>/a\    <allow user="nfc"/>' /run/marble-system-bus.conf
    fi
    dbus-daemon --config-file=/run/marble-system-bus.conf --nofork &
    system_bus=$!
fi
session_bus=
homescreen=
sailjail=
cleanup() {
    if [ -n "$homescreen" ]; then kill "$homescreen" 2>/dev/null || :; fi
    if [ -n "$sailjail" ]; then kill "$sailjail" 2>/dev/null || :; fi
    if [ -n "$session_bus" ]; then kill "$session_bus" 2>/dev/null || :; fi
    if [ "$managed_bus" -eq 0 ]; then kill "$system_bus" 2>/dev/null || :; fi
}
trap 'cleanup' EXIT
trap 'exit 0' TERM INT

export HOME=/home/defaultuser USER=defaultuser LOGNAME=defaultuser
"$run_as" \
    dbus-daemon --session --address="$DBUS_SESSION_BUS_ADDRESS" --nofork &
session_bus=$!
for _ in 1 2 3 4 5 6 7 8 9 10; do
    [ -S /run/marble-user/session-bus ] && [ -S /run/dbus/system_bus_socket ] && break
    sleep 1
done
dbus-send --system --print-reply --dest=org.freedesktop.DBus / \
    org.freedesktop.DBus.GetId
"$run_as" \
    dbus-send --session --print-reply --dest=org.freedesktop.DBus / \
    org.freedesktop.DBus.GetId
if [ -x /usr/bin/sailjaild ]; then
    /usr/bin/sailjaild --systemd &
    sailjail=$!
fi

"$run_as" \
    /usr/libexec/sailfish-homescreen-services &
homescreen=$!
homescreen_registered() {
    "$run_as" dbus-send --session --print-reply --dest=org.freedesktop.DBus / \
        org.freedesktop.DBus.NameHasOwner string:com.jolla.lipstick.ConnectionSelector |
        grep -q 'boolean true'
}
for _ in 1 2 3 4 5 6 7 8 9 10; do
    homescreen_registered && break
    sleep 1
done
homescreen_registered
kill -0 "$system_bus" "$session_bus" "$homescreen"
printf 'sailfish_live_ready|id=%s|version=%s|homescreen_pid=%s|backend=android-kernel\n' \
    "$ID" "$VERSION_ID" "$homescreen"
while kill -0 "$system_bus" "$session_bus" "$homescreen" 2>/dev/null; do
    sleep 15
    kill -0 "$system_bus" "$session_bus" "$homescreen" 2>/dev/null || break
    "$run_as" dbus-send --session --print-reply --dest=org.freedesktop.DBus / \
        org.freedesktop.DBus.GetId >/dev/null
    read -r uptime _ < /proc/uptime
    printf 'sailfish_live_heartbeat|homescreen_pid=%s|uptime=%s\n' "$homescreen" "$uptime"
done
for role in system-bus session-bus homescreen; do
    case "$role" in
        system-bus) pid=$system_bus ;;
        session-bus) pid=$session_bus ;;
        homescreen) pid=$homescreen ;;
    esac
    if ! kill -0 "$pid" 2>/dev/null; then
        result=0
        wait "$pid" || result=$?
        printf 'sailfish_live_process=exited|role=%s|pid=%s|status=%s\n' "$role" "$pid" "$result"
    fi
done
exit 1
