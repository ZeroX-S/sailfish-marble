#!/bin/sh
# Bound LXC startup and report Android's shared property-service socket.
set -eu

stage=/run/marble-halium
config=$stage/android.conf

fail()
{
    printf 'marble_halium_lxc=blocked|reason=%s\n' "$1" >&2
    exit 1
}

stop()
{
    [ -f "$stage/sysctls" ] || return 0
    touch "$stage/stopping"
    if [ "$(lxc-info -n android -sH)" != STOPPED ]; then
        if ! lxc-stop -n android -k && [ "$(lxc-info -n android -sH)" != STOPPED ]; then
            fail container-stop-failed
        fi
    fi
    attempt=0
    while [ -f "$stage/sysctls" ]; do
        [ "$attempt" -lt 10 ] || fail sysctl-restore-timeout
        sleep 1
        attempt=$((attempt + 1))
    done
    [ -f "$stage/stop-result" ] && [ "$(cat "$stage/stop-result")" = 0 ] ||
        fail container-cleanup-failed
}

case "${1:-start}" in
    stop) stop; exit ;;
    start) ;;
    *) exit 2 ;;
esac

[ -f /run/marble-halium-enable ] && [ -f "$stage/mounted" ] ||
    fail candidate-images-not-mounted
[ -f /run/marble-halium-dedicated-kernel ] || fail dedicated-kernel-required
[ -n "${NOTIFY_SOCKET:-}" ] || fail systemd-notify-required
[ ! -e "$stage/socket/property_service" ] || fail property-socket-already-exists
[ "$(lxc-info -n android -sH)" = STOPPED ] || fail container-not-stopped

cp /usr/share/marble-halium/android.conf "$config"
rm -f "$stage/stopping" "$stage/stop-result"
if [ -f /run/marble-halium-enable-graphics ]; then
    /usr/libexec/marble-halium-graphics/prepare-v9-graphics.sh "$config" ||
        fail graphics-device-preparation
fi
# Android init aborts unless it can set its kernel address restrictions and
# ASLR. The dedicated kernel gate makes these shared, transient changes safe
# for the isolated run. Expose only these three paths, leaving proc:mixed.
: > "$stage/sysctls"
for name in kernel/kptr_restrict vm/mmap_rnd_bits vm/mmap_rnd_compat_bits; do
    value=$(cat "/proc/sys/$name") || fail "missing-sysctl-$name"
    case "$value" in
        ''|*[!0-9]*) fail "invalid-sysctl-$name" ;;
    esac
    printf '%s %s\n' "$name" "$value" >> "$stage/sysctls"
    printf 'lxc.mount.entry = /proc/sys/%s proc/sys/%s none bind 0 0\n' "$name" "$name" >> "$config"
done

for node in binder hwbinder vndbinder; do
    dev=/dev/$node
    if [ ! -c "$dev" ]; then
        mkdir -p "$stage/binderfs"
        if ! mountpoint -q "$stage/binderfs"; then
            mount -t binder binder "$stage/binderfs"
        fi
        [ -c "$stage/binderfs/$node" ] || fail "missing-$node"
        [ ! -e "$dev" ] && [ ! -L "$dev" ] || fail "unexpected-$node-path"
        chmod 0666 "$stage/binderfs/$node"
        ln -s "$stage/binderfs/$node" "$dev"
    fi
    device_number=$(stat -L -c '%t:%T' "$dev")
    numbers=$(printf '%d:%d' "0x${device_number%:*}" "0x${device_number#*:}")
    {
        printf 'lxc.cgroup.devices.allow = c %s rwm\n' "$numbers"
        printf 'lxc.cgroup2.devices.allow = c %s rwm\n' "$numbers"
        printf 'lxc.mount.entry = %s dev/%s none bind,create=file 0 0\n' "$dev" "$node"
    } >> "$config"
done

lxc-start -n android -f "$config" -F -l INFO -o "$stage/lxc.log" &
launcher=$!

cleanup()
{
    result=$?
    if kill -0 "$launcher" 2>/dev/null; then
        lxc-stop -n android -k >/dev/null 2>&1 || kill -TERM "$launcher" 2>/dev/null || :
        wait "$launcher" || :
    fi
    if [ -f "$stage/stopping" ]; then
        result=0
    fi
    while read -r name value; do
        case "$name" in
            kernel/kptr_restrict|vm/mmap_rnd_bits|vm/mmap_rnd_compat_bits)
                if [ "$(cat "/proc/sys/$name")" != "$value" ] &&
                    ! printf '%s\n' "$value" > "/proc/sys/$name"; then
                    printf 'marble_halium_lxc=failed|sysctl-restore=%s\n' "$name" >&2
                    result=1
                fi ;;
        esac
    done < "$stage/sysctls"
    if [ -f "$stage/stopping" ]; then
        printf '%s\n' "$result" > "$stage/stop-result"
    fi
    rm "$stage/sysctls"
    exit "$result"
}

trap cleanup EXIT
trap 'exit 1' HUP INT TERM

lxc-wait -n android -s RUNNING -t 15 || fail container-start-timeout
init_pid=$(lxc-info -n android -pH)
case "$init_pid" in
    ''|*[!0-9]*|0|1) fail invalid-container-init-pid ;;
esac

attempt=0
stable=0
while [ "$stable" -lt 3 ]; do
    if ! kill -0 "$launcher" 2>/dev/null || ! kill -0 "$init_pid" 2>/dev/null; then
        fail android-init-exited
    fi
    if [ -S "$stage/socket/property_service" ] &&
        [ -S "/proc/$init_pid/root/dev/socket/property_service" ]; then
        stable=$((stable + 1))
    else
        stable=0
    fi
    [ "$stable" -lt 3 ] || break
    [ "$attempt" -lt 20 ] || fail property-service-timeout
    sleep 1
    attempt=$((attempt + 1))
done
[ "$(lxc-info -n android -pH)" = "$init_pid" ] || fail container-init-changed
printf 'marble_halium_lxc=ready|gate=property-service|pid=%s\n' "$init_pid"
systemd-notify --pid="$$" --ready
wait "$launcher"
