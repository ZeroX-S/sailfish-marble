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

base=/usr/libexec/marble-hadk2-dual/prod/marble-official/start-android
bb=/usr/libexec/marble-official/busybox
policy=/usr/libexec/marble-hadk2-dual/prod/marble-policy-launch/prepare.sh
owns_output=0
scratch=
ready=0
owns_sysctls=0
binder_mount=0
binder_links=
launcher=
reason=base-config
cancelled=0

cleanup()
{
    result=$?
    trap - EXIT HUP INT TERM
    set +e
    if [ -n "$launcher" ]; then
        if [ "$(lxc-info -n android -sH)" != STOPPED ]; then
            "$bb" timeout -k 1 6 lxc-stop -n android -k >/dev/null 2>&1 || :
        fi
        if kill -0 "$launcher" 2>/dev/null; then
            kill -TERM "$launcher" 2>/dev/null || :
        fi
        wait "$launcher" || :
    fi
    [ -z "$scratch" ] || rm -rf -- "$scratch"
    if [ "$owns_output" = 1 ]; then
        if [ "$(lxc-info -n android -sH)" = STOPPED ]; then
            rm -rf -- "$stage/hardware-policy"
        else
            printf 'marble_policy=cleanup-failed|reason=container-still-running\n' >&2
        fi
    fi
    if [ -f "$stage/stopping" ]; then
        result=0
    fi
    if [ "$owns_sysctls" = 1 ]; then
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
        rm -f "$stage/sysctls"
    fi
    if [ "$ready" = 0 ] && [ "$cancelled" = 0 ] && [ ! -e "$stage/stopping" ]; then
        if [ -n "$launcher" ] && [ "$(lxc-info -n android -sH)" = STOPPED ]; then
            rm -f "$stage/socket/property_service"
        fi
        for node in $binder_links; do
            [ "$(readlink "/dev/$node")" != "$stage/binderfs/$node" ] || rm -f "/dev/$node"
        done
        [ "$binder_mount" = 0 ] || umount "$stage/binderfs"
        printf 'marble_policy=fallback|reason=%s|status=%s\n' "$reason" "$result" >&2
        exec "$base" start
    fi
    exit "$result"
}

trap cleanup EXIT
trap 'cancelled=1; exit 1' HUP INT TERM

cp /usr/share/marble-halium/android.conf "$config"
printf "%s\n" "lxc.include = /etc/marble-halium/codec2-software/android.conf" >> "$config"
rm -f "$stage/stopping" "$stage/stop-result"
# Android init aborts unless it can set its kernel address restrictions and
# ASLR. The dedicated kernel gate makes these shared, transient changes safe
# for the isolated run. Expose only these three paths, leaving proc:mixed.
(set -C; : > "$stage/sysctls")
owns_sysctls=1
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
            binder_mount=1
        fi
        [ -c "$stage/binderfs/$node" ] || fail "missing-$node"
        [ ! -e "$dev" ] && [ ! -L "$dev" ] || fail "unexpected-$node-path"
        chmod 0666 "$stage/binderfs/$node"
        ln -s "$stage/binderfs/$node" "$dev"
        binder_links="$binder_links $node"
    fi
    device_number=$(stat -L -c '%t:%T' "$dev")
    numbers=$(printf '%d:%d' "0x${device_number%:*}" "0x${device_number#*:}")
    {
        printf 'lxc.cgroup.devices.allow = c %s rwm\n' "$numbers"
        printf 'lxc.cgroup2.devices.allow = c %s rwm\n' "$numbers"
        printf 'lxc.mount.entry = %s dev/%s none bind,create=file 0 0\n' "$dev" "$node"
    } >> "$config"
done

reason=staging
[ ! -e "$stage/hardware-policy" ] && [ ! -L "$stage/hardware-policy" ] || fail occupied
owns_output=1
scratch=$(mktemp -d "$stage/.hardware.XXXXXXXX")
MARBLE_POLICY_SCRATCH=$scratch "$bb" timeout -k 3 35 /bin/sh "$policy" --stage || fail policy-preparation
rm -rf -- "$scratch"
scratch=
config=$stage/hardware-policy/android.conf
[ -f "$config" ] && [ ! -L "$config" ] || fail policy-config-unavailable
reason=lxc-startup
lxc-start -n android -f "$config" -F -l INFO -o "$stage/lxc.log" &
launcher=$!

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
ready=1
printf 'marble_policy=selected|mounts=42|state=ready\n'
wait "$launcher"
