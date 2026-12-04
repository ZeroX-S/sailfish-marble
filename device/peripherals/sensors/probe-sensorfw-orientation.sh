#!/bin/sh
set -eu

test "$#" -ge 1
test "$#" -le 2
scope=$1
bus_mode=${2:-isolated}
serve=0
case "$bus_mode" in
    isolated|system) ;;
    serve) bus_mode=system; serve=1 ;;
    *) exit 2 ;;
esac
bb=/usr/local/libexec/marble-netboot/busybox
bundle=$(CDPATH='' cd "$(dirname "$0")" && pwd)
test -d /run/marble-slpi-probe.lock
test -r /sys/class/misc/uinput/dev
if pgrep -x sensorfwd >/dev/null; then
    printf 'marble_sensorfw=blocked|reason=already-running\n' >&2
    exit 1
fi

nodes=$(mktemp -d /dev/ssc-sensorfw.XXXXXX)
bridges=
physical_sensors='accelerometer light proximity gyroscope magnetometer'
sensorfw=
bus_pid=
bus_policy=

reload_system_bus()
{
    busctl --system --no-pager call org.freedesktop.DBus /org/freedesktop/DBus org.freedesktop.DBus ReloadConfig
}

stop_child()
{
    pid=$1
    [ -n "$pid" ] || return 0
    kill "$pid" 2>/dev/null || :
    for _ in 1 2 3; do
        kill -0 "$pid" 2>/dev/null || break
        sleep 0.3
    done
    kill -KILL "$pid" 2>/dev/null || :
    wait "$pid" 2>/dev/null || :
}

cleanup()
{
    stop_child "$sensorfw"
    stop_child "$bus_pid"
    for bridge in $bridges; do stop_child "$bridge"; done
    for path in "$nodes/"*; do [ ! -e "$path" ] || "$bb" unlink "$path"; done
    rmdir "$nodes"
    for name in $physical_sensors sensorfw bus; do
        log=$scope/$name.log
        [ ! -r "$log" ] || tail -12 "$log"
    done
    if [ -n "$bus_policy" ]; then
        "$bb" unlink "$bus_policy"
        reload_system_bus
    fi
}
trap cleanup EXIT
trap 'exit 1' INT TERM

IFS=: read -r major minor < /sys/class/misc/uinput/dev
"$bb" mknod -m 0600 "$nodes/uinput" c "$major" "$minor"
for sensor in $physical_sensors; do
    log=$scope/$sensor.log
    "$bundle/lib/ld-linux-aarch64.so.1" --library-path "$bundle/lib" "$bundle/ssc-accelerometer-uinput" \
        "$nodes/uinput" "$sensor" > "$log" 2>&1 &
    bridge=$!
    bridges="$bridges $bridge"
    for _ in 1 2 3 4 5 6 7 8; do
        kill -0 "$bridge"
        if grep -q "^marble_${sensor}_evdev=ready" "$log" &&
                grep -q "^marble_${sensor}_evdev=sample" "$log"; then break; fi
        sleep 1
    done
    grep "^marble_${sensor}_evdev=sample" "$log"
    input=$(sed -n -E "s/^marble_${sensor}_evdev=ready\|device=(input[0-9]+)$/\1/p" "$log")
    test -n "$input"
    for sys in /sys/class/input/"$input"/event*; do
        test -r "$sys/dev"
        IFS=: read -r major minor < "$sys/dev"
        "$bb" mknod -m 0600 "$nodes/$sensor" c "$major" "$minor"
        break
    done
    test -c "$nodes/$sensor"
done

if [ "$bus_mode" = system ]; then
    unset DBUS_SYSTEM_BUS_ADDRESS
    policy=/etc/dbus-1/system.d/90-marble-ssc-probe.conf
    test ! -e "$policy"
    test ! -L "$policy"
    (umask 022; set -C; cat > "$policy") <<'CONFIG'
<busconfig>
  <policy user="root">
    <allow own="com.nokia.SensorService"/>
  </policy>
  <policy user="defaultuser">
    <allow send_destination="com.nokia.SensorService"/>
  </policy>
</busconfig>
CONFIG
    bus_policy=$policy
    reload_system_bus
else
    export DBUS_SYSTEM_BUS_ADDRESS="unix:path=$scope/sensorfw-bus"
    cat > "$scope/sensorfw-bus.conf" <<CONFIG
<busconfig>
  <type>system</type>
  <listen>$DBUS_SYSTEM_BUS_ADDRESS</listen>
  <auth>EXTERNAL</auth>
  <policy user="root">
    <allow own="com.nokia.SensorService"/>
    <allow send_destination="*"/>
    <allow receive_sender="*"/>
  </policy>
</busconfig>
CONFIG
    dbus-daemon --nofork --config-file="$scope/sensorfw-bus.conf" > "$scope/bus.log" 2>&1 &
    bus_pid=$!
    for _ in 1 2 3 4; do [ ! -S "$scope/sensorfw-bus" ] || break; sleep 1; done
    test -S "$scope/sensorfw-bus"
fi

mkdir "$scope/sensorfw.conf.d"
cat > "$scope/sensord.conf" <<CONFIG
[plugins]
accelerometeradaptor = accelerometeradaptor
alsadaptor = alsadaptor-evdev
proximityadaptor = proximityadaptor-evdev
gyroscopeadaptor = gyroadaptor-evdev
magnetometeradaptor = magnetometeradaptor-evdev

[accelerometer]
device = $nodes/accelerometer
multiplier = 1

[als]
device = $nodes/light

[proximity]
device = $nodes/proximity

[gyroscope]
device = $nodes/gyroscope

[magnetometer]
device = $nodes/magnetometer
needs_calibration = false
scale_coefficient = 1
CONFIG
set -- /usr/sbin/sensorfwd --config-file="$scope/sensord.conf" --config-dir="$scope/sensorfw.conf.d" \
    --no-context-info --no-magnetometer-bg-calibration --log-level=warning
if [ -d "$bundle/sensorfw" ]; then
    set -- "$bb" unshare -m /bin/sh -c '
        set -eu
        mount --make-rprivate /
        for plugin in libalssensor-qt5.so libproximitysensor-qt5.so libproximityadaptor-evdev-qt5.so \
                libaccelerometeradaptor-qt5.so libgyroadaptor-evdev-qt5.so libmagnetometeradaptor-evdev-qt5.so; do
            mount --bind "$1/$plugin" "/usr/lib64/sensord-qt5/$plugin"
        done
        shift
        exec "$@"
    ' sensorfw "$bundle/sensorfw" "$@"
fi
"$@" > "$scope/sensorfw.log" 2>&1 &
sensorfw=$!

for _ in 1 2 3 4 5; do
    kill -0 "$sensorfw"
    if busctl --no-pager list | grep -q '^com.nokia.SensorService[[:space:]]'; then break; fi
    sleep 1
done
busctl --no-pager list | grep '^com.nokia.SensorService[[:space:]]'

set -- "$bundle/lib/ld-linux-aarch64.so.1" --library-path "$bundle/lib" "$bundle/probe-sensorfw-bus"
if [ "$bus_mode" = system ]; then set -- "$@" --as-defaultuser; fi
"$@"
printf 'marble_sensorfw_bus=ready|mode=%s\n' "$bus_mode"
if [ "$serve" -eq 1 ]; then
    if [ -n "${NOTIFY_SOCKET:-}" ]; then
        systemd-notify --ready --status='Marble physical sensors available on the system bus'
    fi
    while kill -0 "$sensorfw" $bridges 2>/dev/null; do sleep 2; done
    printf 'marble_sensorfw_bus=failed|reason=backend-exited\n' >&2
    exit 1
fi
