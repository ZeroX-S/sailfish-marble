#!/bin/sh
set -eu

bb=/usr/local/libexec/marble-netboot/busybox
bundle=/marble-native-haptics
work=/run/marble-haptics
run_as=/usr/local/libexec/run-as-sailfish
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
export HOME=/home/defaultuser USER=defaultuser LOGNAME=defaultuser
export DBUS_SYSTEM_BUS_ADDRESS=unix:path=/run/dbus/system_bus_socket
export DBUS_SESSION_BUS_ADDRESS=unix:path=/run/marble-user/session-bus
export XDG_RUNTIME_DIR=/run/marble-user

cd "$bundle"
test "$(cat kernel.release)" = "$(uname -r)"
"$bb" sha256sum -c SHA256SUMS >/dev/null
while IFS= read -r module; do
    name=$(printf '%s' "${module%.ko}" | tr '-' '_')
    if [ ! -d "/sys/module/$name" ]; then
        "$bb" insmod "modules/$module"
    fi
done < modules.load

event=
for _ in 1 2 3 4 5 6; do
    for node in /sys/class/input/event*; do
        if [ -r "$node/device/name" ] && [ "$(cat "$node/device/name")" = qcom-hv-haptics ]; then
            event=$node
            break
        fi
    done
    [ -z "$event" ] || break
    sleep 1
done
test -n "$event"
device=/dev/input/${event##*/}
IFS=: read -r major minor < "$event/dev"
mkdir -p /dev/input
[ -c "$device" ] || "$bb" mknod -m 0660 "$device" c "$major" "$minor"
test "$(stat -Lc '%t:%T' "$device")" = "$(printf '%x:%x' "$major" "$minor")"
chown defaultuser:defaultuser "$device"
chmod 0660 "$device"
ln -sfn "$device" /dev/input/marble-haptics

mkdir -p "$work/lib" "$work/plugins.d"
ln -sfn /usr/share/ngfd/ngfd.ini "$work/ngfd.ini"
ln -sfn /usr/share/ngfd/events.d "$work/events.d"
for file in /usr/share/ngfd/plugins.d/*.ini; do
    ln -sfn "$file" "$work/plugins.d/${file##*/}"
done
ln -sfn /etc/marble-ffmemless.ini "$work/plugins.d/90-marble-ffmemless.ini"
for file in /usr/lib64/ngf/*.so; do
    ln -sfn "$file" "$work/lib/${file##*/}"
done
ln -sfn "$bundle/lib/libngfd_ffmemless.so" "$work/lib/libngfd_ffmemless.so"

name_is_owned()
{
    "$run_as" busctl --address="$1" call org.freedesktop.DBus /org/freedesktop/DBus \
        org.freedesktop.DBus NameHasOwner s "$2" | grep -Fxq 'b true'
}

profile=
ngfd=
cleanup()
{
    for pid in "$ngfd" "$profile"; do
        [ -z "$pid" ] || kill "$pid" 2>/dev/null || :
    done
}
trap cleanup EXIT
trap 'exit 1' INT TERM
if ! name_is_owned "$DBUS_SESSION_BUS_ADDRESS" com.nokia.profiled; then
    "$run_as" /usr/bin/profiled &
    profile=$!
    for _ in 1 2 3 4 5 6; do
        if name_is_owned "$DBUS_SESSION_BUS_ADDRESS" com.nokia.profiled; then break; fi
        kill -0 "$profile"
        sleep 1
    done
fi
name_is_owned "$DBUS_SESSION_BUS_ADDRESS" com.nokia.profiled

NGF_CONF_PATH="$work" NGF_PLUGIN_PATH="$work/lib" "$run_as" /usr/bin/ngfd &
ngfd=$!
for _ in 1 2 3 4 5 6; do
    if name_is_owned "$DBUS_SYSTEM_BUS_ADDRESS" com.nokia.NonGraphicFeedback1.Backend; then
        printf 'marble_native_haptics=service-ready|event=%s|backend=ffmemless\n' "${event##*/}"
        wait "$ngfd"
        exit
    fi
    kill -0 "$ngfd"
    sleep 1
done
exit 1
