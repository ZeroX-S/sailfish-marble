#!/usr/bin/env bash
set -euo pipefail

preview=$(cd "$(dirname "$0")" && pwd)
serial=${1:?Marble ADB serial required}
id=${2:?Live rootfs ID required}
module=${3:?Weston 10 preview-seat module required}
out=${4:?Evidence directory required}
mode=${5:-settings}
[[ "$id" =~ ^[a-f0-9]{8}$ && -f "$module" ]]
case "$mode" in
    settings) port=18743; name=preview ;;
    lipstick) port=18744; name=lipstick-preview ;;
    *) exit 2 ;;
esac

device=(adb -s "$serial")
base="/data/local/tmp/marble-sailfish-live-$id"
group="/sys/fs/cgroup/marble-sailfish-$id"
adb_state=$("${device[@]}" shell -n 'getprop ro.product.device; getprop ro.product.model; getprop ro.boot.slot_suffix; getprop sys.boot_completed; id -u')
[[ "$adb_state" == $'marble\n23049RAD8C\n_b\n1\n2000' ]]
boot_id=$("${device[@]}" shell -n cat /proc/sys/kernel/random/boot_id)
"${device[@]}" shell -n "grep -q '^sailfish_live_ready' '$base/live.log'"
mkdir -p "$out"
url_file="$out/device-$name.url"
if [[ -s "$url_file" ]]; then
    url=$(cat "$url_file")
    [[ "$url" =~ ^http://127\.0\.0\.1:$port/([a-f0-9]{32})/$ ]]
    token=${BASH_REMATCH[1]}
else
    token=$(openssl rand -hex 16)
    (umask 077; printf 'http://127.0.0.1:%s/%s/\n' "$port" "$token" > "$url_file")
fi
expected=$(openssl dgst -sha256 -r "$module" | awk '{print $1}')

wait_uid() {
    local i
    for ((i=0; i<25; i++)); do
        if [[ $("${device[@]}" shell -n id -u 2>/dev/null || true) == "$1" ]]; then return 0; fi
        sleep 1
    done
    return 1
}

for item in start-session.sh run-in-live-namespace.sh serve.py; do
    "${device[@]}" push "$preview/$item" "$base/$name-$item"
done
"${device[@]}" push "$module" "$base/$name-seat.so"
trap '"${device[@]}" unroot >/dev/null 2>&1 || true; wait_uid 2000' EXIT
"${device[@]}" root
wait_uid 0
"${device[@]}" shell -T /system/bin/sh -s -- "$base" "$group" "$port" "$token" "$mode" "$name" "$expected" <<'DEVICE'
set -eu
base=$1
group=$2
port=$3
token=$4
mode=$5
name=$6
expected=$7
root="$base/root"
pid=$(cat "$base/launcher.pid")
grep -qx "$pid" "$group/cgroup.procs"
printf '%s  %s\n' "$expected" "$base/$name-seat.so" | sha256sum -c

pidfile="$base/$name-launcher.pid"
if [ -s "$pidfile" ]; then
    old=$(cat "$pidfile")
    if grep -qx "$old" "$group/cgroup.procs"; then
        case "$(tr '\000' ' ' < "/proc/$old/cmdline")" in
            *'/usr/local/libexec/marble-start-preview.sh '*) ;;
            *) exit 2 ;;
        esac
        kill -TERM "$old"
        for attempt in 1 2 3 4 5 6 7 8 9 10; do
            if ! grep -qx "$old" "$group/cgroup.procs"; then break; fi
            sleep 1
        done
        ! grep -qx "$old" "$group/cgroup.procs"
    fi
fi

install_file() {
    cp "$1" "$2.new"
    chmod 0755 "$2.new"
    mv -f "$2.new" "$2"
}
install_file "$base/$name-seat.so" "$root/marble-weston/lib/weston/preview-seat.so"
install_file "$base/$name-start-session.sh" "$root/usr/local/libexec/marble-start-preview.sh"
install_file "$base/$name-serve.py" "$root/usr/local/libexec/marble-serve-preview.py"

umask 022
/system/bin/toybox nohup /system/bin/setsid /system/bin/nsenter -t "$pid" -m -- \
    /system/bin/unshare -m /system/bin/sh "$base/$name-run-in-live-namespace.sh" "$base" "$group" "$port" "$token" "$mode" \
    </dev/null > "$base/$name.log" 2>&1 &
printf '%s\n' "$!" > "$pidfile"
DEVICE

for ((i=0; i<25; i++)); do
    if "${device[@]}" shell -n "grep -q '^marble_interactive_preview=ready' '$base/$name.log'"; then break; fi
    sleep 1
done
"${device[@]}" shell -n "cat '$base/$name.log'; grep -q '^marble_interactive_preview=ready' '$base/$name.log'" |
    tee "$out/device-$name.log"
"${device[@]}" unroot
wait_uid 2000
trap - EXIT
[[ $("${device[@]}" shell -n cat /proc/sys/kernel/random/boot_id) == "$boot_id" ]]
