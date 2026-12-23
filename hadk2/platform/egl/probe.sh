#!/usr/bin/env bash
set -euo pipefail

serial=${1:?supply the marble ADB serial}
build=$(cd "${2:?supply the verified EGL probe build directory}" && pwd)
runner=$(cd "$(dirname "$0")" && pwd)/run-on-device.sh
archive=$build/marble-egl.tgz
mount_binary=$build/egl-probe-mount
(
    cd "$build"
    grep -Ex '[0-9a-f]{64}  marble-egl\.tgz' SHA256SUMS | shasum -a 256 -c
    grep -Ex '[0-9a-f]{64}  egl-probe-mount' SHA256SUMS | shasum -a 256 -c
)

device=(adb -s "$serial")
property() { "${device[@]}" shell -n getprop "$1" | tr -d '\r'; }
uid() { "${device[@]}" shell -n id -u | tr -d '\r'; }
wait_for_uid() {
    local i
    for ((i=0; i<25; i++)); do
        if [[ $(uid 2>/dev/null || true) == "$1" ]]; then
            return 0
        fi
        sleep 1
    done
    return 1
}

[[ $(property ro.product.device) == marble && $(property ro.product.model) == 23049RAD8C ]]
[[ $(property ro.lineage.version) == 22.2-20251007-NIGHTLY-marble ]]
[[ $(property ro.boot.slot_suffix) == _b && $(property sys.boot_completed) == 1 ]]
[[ $(uid) == 2000 ]]
boot_id=$("${device[@]}" shell -n cat /proc/sys/kernel/random/boot_id)

id=$(openssl rand -hex 8)
root=/data/local/tmp/sailfish-egl-${id}
temporary=${root}.tgz
entry=${root}.sh
helper=${root}.mount

restore() {
    local status=$? cleanup_failed=0
    trap - EXIT
    "${device[@]}" shell -n "rm -f '$temporary' '$entry' '$helper'; if [ -d '$root' ]; then rmdir '$root'; fi" ||
        cleanup_failed=1
    "${device[@]}" unroot && wait_for_uid 2000 ||
        cleanup_failed=1
    if (( cleanup_failed )) ||
       [[ $("${device[@]}" shell -n cat /proc/sys/kernel/random/boot_id) != "$boot_id" ]]; then
        echo 'marble_egl_cleanup=failed' >&2
        exit 1
    fi
    echo 'marble_egl_cleanup=ready|adb_uid=2000|boot=unchanged'
    exit "$status"
}
trap restore EXIT
"${device[@]}" root
wait_for_uid 0
"${device[@]}" push "$archive" "$temporary"
"${device[@]}" push "$runner" "$entry"
"${device[@]}" push "$mount_binary" "$helper"
"${device[@]}" shell -n "set -e; chmod 0700 '$helper'; mkdir '$root'; timeout 35 unshare -m /system/bin/sh '$entry' '$root' '$temporary' '$helper'"
