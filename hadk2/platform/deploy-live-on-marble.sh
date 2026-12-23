#!/usr/bin/env bash
set -euo pipefail

platform=$(cd "$(dirname "$0")" && pwd)
serial=$1
archive=$(cd "$2" && pwd)
id=$(openssl rand -hex 4)
base="/data/local/tmp/marble-sailfish-live-$id"
group="/sys/fs/cgroup/marble-sailfish-$id"
device=(adb -s "$serial")

props=$("${device[@]}" shell -n 'getprop ro.product.device; getprop ro.product.model; getprop ro.boot.slot_suffix; getprop sys.boot_completed; id -u')
[[ "$props" == $'marble\n23049RAD8C\n_b\n1\n2000' ]]
before=$("${device[@]}" shell -n cat /proc/sys/kernel/random/boot_id)
checksums=$(mktemp)
trap 'rm -f "$checksums"' EXIT
for file in rootfs.tar.gz mount-helper; do
    expected=$(awk -v file="$file" '$2 == file {print $1}' "$archive/SHA256SUMS")
    actual=$(openssl dgst -sha256 -r "$archive/$file" | awk '{print $1}')
    [[ "$actual" == "$expected" && "$actual" =~ ^[a-f0-9]{64}$ ]]
    printf '%s  %s\n' "$actual" "$file" >> "$checksums"
done

"${device[@]}" shell -n "mkdir -m 0755 '$base'"
"${device[@]}" push "$archive/rootfs.tar.gz" "$base/rootfs.tar.gz"
"${device[@]}" push "$archive/mount-helper" "$base/mount-helper"
"${device[@]}" push "$checksums" "$base/device-files.sha256"
"${device[@]}" push "$platform/run-live-on-android.sh" "$base/run-live-on-android.sh"

wait_uid() {
    local i
    for ((i=0; i<25; i++)); do
        if [[ $("${device[@]}" shell -n id -u 2>/dev/null || true) == "$1" ]]; then
            return 0
        fi
        sleep 1
    done
    return 1
}
trap '"${device[@]}" unroot >/dev/null 2>&1 || true; rm -f "$checksums"' EXIT
"${device[@]}" root
wait_uid 0
"${device[@]}" shell -T /system/bin/sh -s -- "$base" "$group" <<'ANDROID'
set -eu
base=$1
group=$2
cd "$base"
sha256sum -c device-files.sha256
mkdir -m 0755 root "$group"
tar -xzf rootfs.tar.gz -C root
chmod 0755 mount-helper
umask 022
/system/bin/toybox nohup /system/bin/setsid /system/bin/unshare -m /system/bin/sh \
    "$base/run-live-on-android.sh" "$base" "$group" </dev/null > "$base/live.log" 2>&1 &
printf '%s\n' "$!" > "$base/launcher.pid"
ANDROID

for ((i=0; i<25; i++)); do
    if "${device[@]}" shell -n "grep -q '^sailfish_live_ready' '$base/live.log'"; then break; fi
    sleep 1
done
"${device[@]}" shell -n "cat '$base/live.log'; grep -q '^sailfish_live_ready' '$base/live.log'"
heartbeat_count() {
    "${device[@]}" shell -n "awk '/^sailfish_live_heartbeat/ {count++} END {print count+0}' '$base/live.log'"
}
previous_heartbeats=$(heartbeat_count)
"${device[@]}" unroot
wait_uid 2000
trap 'rm -f "$checksums"' EXIT
[[ $("${device[@]}" shell -n cat /proc/sys/kernel/random/boot_id) == "$before" ]]
for ((i=0; i<24; i++)); do
    if [[ $(heartbeat_count) -gt "$previous_heartbeats" ]]; then
        printf 'sailfish_live_state=ready|device=%s|location=%s\n' "$serial" "$base"
        exit 0
    fi
    sleep 1
done
printf 'Sailfish heartbeat did not advance after ADB restored ordinary privileges\n' >&2
exit 1
