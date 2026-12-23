#!/bin/bash
export COPYFILE_DISABLE=1
# Exercise the Camera3 module on the verified temporary Marble boot.
set -euo pipefail

if [[ $# != 3 && $# != 4 ]]; then
    printf 'Usage: %s TRIAL_OUTPUT CAMERA_PAYLOAD SSH_IDENTITY [--bars | --jpeg-bars | --provider | --framework | --preview | --gst-preview | --gst-camera | --sailfish-app | --sailfish-app-stock | --sailfish-app-capture]\n' "$0" >&2
    exit 2
fi
session=$1
payload=$2
identity=$3
mode=${4:-}
run=7b02612010000053
boot=$(sed -n 's/.*|boot_id=\([^|]*\)|.*/\1/p' "$session/boot/status.log")
[[ $boot =~ ^[a-f0-9-]{36}$ ]]
grep -Fq "marble_halium_development_probe=ready|id=$run|boot_id=$boot|" "$session/boot-launch.log"
case "$mode" in
    --bars) probe_mode=--android-camera3-bars ;;
    --jpeg-bars) probe_mode=--android-camera3-jpeg-bars ;;
    --provider) probe_mode=--android-camera3-provider ;;
    --framework) probe_mode=--android-camera3-framework ;;
    --preview) probe_mode=--android-camera3-preview ;;
    --gst-preview) probe_mode=--android-camera3-gst-preview ;;
    --gst-camera) probe_mode=--android-camera3-gst-camera ;;
    --sailfish-app) probe_mode=--android-camera3-sailfish-app ;;
    --sailfish-app-stock) probe_mode=--android-camera3-sailfish-app-stock ;;
    --sailfish-app-capture) probe_mode=--android-camera3-sailfish-app-capture ;;
    '') probe_mode=--android-camera3 ;;
    *) exit 2 ;;
esac
(cd "$payload"; shasum -a 256 -c SHA256SUMS >/dev/null)
manifest=$(shasum -a 256 "$payload/SHA256SUMS" | awk '{print $1}')

read -r -d '' setup <<'PHONE' || :
set -eu
umask 077
boot=$1
run=$2
manifest=$3
[ "$(cat /proc/sys/kernel/random/boot_id)" = "$boot" ]
[ "$(cat /marble-net/mainline-identity)" = "$run physical marble" ]
[ "$(findmnt -nr -o FSTYPE --target /run)" = tmpfs ]
work=$(mktemp -d /run/marble-imx355-id.XXXXXX)
trap 'rm -r -- "$work"' EXIT
tar -xf - -C "$work"
(cd "$work"; printf '%s  SHA256SUMS\n' "$manifest" | sha256sum -c -)
sh "$work/probe-imx355-id.sh" "$boot" "$run" "$4"
PHONE

setup=$(python3 -c 'from shlex import quote; import sys; print(quote(sys.argv[1]))' "$setup")
COPYFILE_DISABLE=1 tar --exclude='._*' --exclude='.DS_Store' -cf - -C "$payload" . |
    ssh -T -o BatchMode=yes -o IdentitiesOnly=yes -o StrictHostKeyChecking=yes \
        -o "UserKnownHostsFile=$session/boot/known_hosts" -o ConnectTimeout=5 -o ServerAliveInterval=4 \
        -o ServerAliveCountMax=3 -i "$identity" -p 2222 root@192.168.231.1 \
        "sh -c $setup camera3 '$boot' '$run' '$manifest' '$probe_mode'"
