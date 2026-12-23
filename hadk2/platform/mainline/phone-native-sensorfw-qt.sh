#!/bin/sh
# Consume live SSC streams while the pinned mainline SLPI retest daemon is running.
set -eu
export PATH=/sbin:/usr/sbin:/usr/bin:/bin LC_ALL=C

fail()
{
    printf 'marble_phone_sensorfw=blocked|reason=%s\n' "$1"
    exit 1
}

[ "$#" -eq 3 ] || exit 2
sensor_boot=$1
sensor_run=$2
sensor_registry_pid=$3
bb=/marble-net/.watchdog/busybox
[ "$(cat /proc/sys/kernel/random/boot_id)" = "$sensor_boot" ] || fail different-boot
[ "$(cat /marble-net/mainline-identity)" = "$sensor_run physical marble" ] || fail board-identity
[ "$(findmnt -nr -o FSTYPE --target /)" = tmpfs ] || fail root-not-ram
[ "$(findmnt -nr -o FSTYPE --target /run)" = tmpfs ] || fail run-not-ram
[ -d /run/marble-sensor-retest.lock ] && [ -f /marble-net/session-kept ] || fail no-sensor-retest
case "$sensor_registry_pid" in ''|*[!0-9]*|0|1) fail invalid-registry-pid ;; esac
kill -0 "$sensor_registry_pid" 2>/dev/null || fail registry-not-running
[ "$(id -u defaultuser)" = 100000 ] || fail unexpected-app-user
[ "$(cat /sys/class/udc/a600000.usb/state)" = configured ] || fail no-ecm

payload=$(realpath "$(dirname "$0")")
case "$payload" in /run/*) ;; *) fail payload-outside-run ;; esac
cd "$payload"
sha256sum -c SHA256SUMS >/dev/null || fail bundle-digest
library_path=$payload/../sensor-runtime/ssc/lib
[ -r "$library_path/libssc.so.1" ] || fail no-ssc-runtime
[ -x /usr/sbin/sensorfwd ] && [ -x /usr/bin/dbus-daemon ] || fail no-stock-runtime
[ -d /etc/xdg ] && [ -r /sys/class/misc/uinput/dev ] || fail no-sensor-substrate
if [ ! -d /sys/module/evdev ]; then
    "$bb" insmod "$payload/evdev.ko" || [ -d /sys/module/evdev ] || fail evdev-module
fi

scope=$(mktemp -d /run/marble-native-sensorfw.XXXXXX)
cleanup()
{
    rm -rf -- "$scope"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
chmod 0755 "$scope"

"$bb" unshare -m sh -s -- "$payload" "$scope" "$library_path" "$sensor_registry_pid" "$bb" <<'INNER'
set -eu
payload=$1
scope=$2
library_path=$3
registry_pid=$4
bb=$5
bridge_pids=
bus_pid=
daemon_pid=

fail()
{
    printf 'marble_phone_sensorfw=blocked|reason=%s\n' "$1"
    exit 1
}

cleanup()
{
    for pid in "$daemon_pid" $bridge_pids "$bus_pid"; do
        [ -n "$pid" ] || continue
        kill "$pid" 2>/dev/null || :
    done
    for pid in "$daemon_pid" $bridge_pids "$bus_pid"; do
        [ -n "$pid" ] || continue
        wait "$pid" 2>/dev/null || :
    done
    for log in sensorfwd bus; do
        [ ! -f "$scope/$log.log" ] || tail -12 "$scope/$log.log"
    done
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

mount --make-rprivate /
mkdir "$scope/dev" "$scope/run" "$scope/empty-config" "$scope/xdg" "$scope/stock-bus"
chmod 0755 "$scope/run" "$scope/xdg" "$scope/stock-bus"
mount -t tmpfs -o nosuid,dev,noexec,mode=0700,size=64k tmpfs "$scope/dev"
cp -Rp /etc/xdg/. "$scope/xdg/"
[ ! -L "$scope/xdg/QtProject" ] || fail unexpected-qt-config-link
mkdir -p "$scope/xdg/QtProject"
chmod 0755 "$scope/xdg/QtProject"
[ ! -L "$scope/xdg/QtProject/Sensors.conf" ] || fail unexpected-sensors-conf-link
install -m 0644 "$payload/Sensors.conf" "$scope/xdg/QtProject/Sensors.conf"
mount --bind "$scope/xdg" /etc/xdg
mount -o remount,bind,ro /etc/xdg
for plugin in "$payload"/plugins/*.so; do
    target=/usr/lib64/sensord-qt5/${plugin##*/}
    [ -f "$target" ] || fail missing-stock-adaptor
    mount --bind "$plugin" "$target"
    mount -o remount,bind,ro "$target"
done

IFS=: read -r major minor < /sys/class/misc/uinput/dev
"$bb" mknod -m 0600 "$scope/dev/uinput" c "$major" "$minor"
polls='1 2 3 4 5 6 7 8 9 10 11 12 13 14 15'
for sensor in accelerometer gyroscope magnetometer light proximity; do
    kill -0 "$registry_pid" 2>/dev/null || fail registry-exited
    file=$scope/$sensor.log
    LD_LIBRARY_PATH="$library_path" "$payload/ssc-accelerometer-uinput" "$scope/dev/uinput" "$sensor" > "$file" 2>&1 &
    bridge=$!
    bridge_pids="$bridge_pids $bridge"
    for poll in $polls; do
        kill -0 "$bridge" 2>/dev/null || { tail -8 "$file"; fail "ssc-bridge-$sensor"; }
        if grep -q "^marble_${sensor}_evdev=sample|" "$file"; then break; fi
        sleep 1
    done
    if ! grep -q "^marble_${sensor}_evdev=sample|" "$file"; then
        tail -8 "$file"
        fail "ssc-no-sample-$sensor"
    fi
    input=$(sed -n -E "s/^marble_${sensor}_evdev=ready\\|device=(input[0-9]+)$/\\1/p" "$file")
    [ -n "$input" ] || fail "no-evdev-input-$sensor"
    set -- /sys/class/input/"$input"/event*/dev
    [ "$#" -eq 1 ] && [ -r "$1" ] || fail "no-evdev-event-$sensor"
    IFS=: read -r major minor < "$1"
    "$bb" mknod -m 0600 "$scope/dev/marble-$sensor" c "$major" "$minor"
    printf 'marble_sensorfw_phone_bridge=ready|type=%s|source=live-ssc\n' "$sensor"
done

sed "s@/dev/input/marble-@$scope/dev/marble-@g" "$payload/sensord.conf" > "$scope/sensord.conf"
install -m 0755 "$payload/probe-qt-sensorfw" "$scope/probe-qt-sensorfw"
[ -d /run/dbus ] || fail missing-stock-bus-directory
mount --bind "$scope/stock-bus" /run/dbus
export DBUS_SYSTEM_BUS_ADDRESS=unix:path=/run/dbus/system_bus_socket
export SENSORFW_SOCKET_PATH="$scope"
export QT_PLUGIN_PATH=/usr/lib64/qt5/plugins
umask 022
/usr/bin/dbus-daemon --system --nofork --nopidfile > "$scope/bus.log" 2>&1 &
bus_pid=$!
for poll in $polls; do
    kill -0 "$bus_pid" 2>/dev/null || fail private-stock-bus
    [ ! -S /run/dbus/system_bus_socket ] || break
    sleep 1
done
[ -S /run/dbus/system_bus_socket ] || fail missing-stock-bus
/usr/sbin/sensorfwd --config-file="$scope/sensord.conf" --config-dir="$scope/empty-config" \
    --no-context-info --no-magnetometer-bg-calibration --log-level=warning > "$scope/sensorfwd.log" 2>&1 &
daemon_pid=$!
for poll in $polls; do
    kill -0 "$daemon_pid" 2>/dev/null || fail stock-sensorfwd
    [ ! -S "$scope/run/sensord.sock" ] || break
    sleep 1
done
[ -S "$scope/run/sensord.sock" ] || fail missing-private-sensor-socket

is_app_bus_ready()
{
    "$bb" timeout -k 1 3 runuser -u defaultuser -- gdbus call --system --dest org.freedesktop.DBus \
        --object-path /org/freedesktop/DBus --method org.freedesktop.DBus.NameHasOwner \
        com.nokia.SensorService 2>/dev/null | grep -Fxq '(true,)'
}
for poll in 1 2 3 4 5; do
    is_app_bus_ready && break
    sleep 1
done
is_app_bus_ready || fail defaultuser-sensor-service
printf 'marble_phone_sensorfw=ready|scope=stock-policy-private-bus|uid=100000\n'
"$bb" timeout -k 1 35 runuser -u defaultuser -- "$scope/probe-qt-sensorfw" --catalog-only
"$bb" timeout -k 1 45 runuser -u defaultuser -- "$scope/probe-qt-sensorfw" --read
kill -0 "$registry_pid" 2>/dev/null || fail registry-exited
printf 'marble_phone_sensorfw_qt=ready|source=live-ssc|scope=default-application-readback\n'
INNER
