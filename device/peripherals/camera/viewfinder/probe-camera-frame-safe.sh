#!/bin/sh
set -eu
[ "$#" -eq 2 ] && [ "$2" = --accept-reset-risk ] || {
    printf 'usage: %s EXPECTED_BOOT_ID --accept-reset-risk\n' "$0" >&2
    exit 2
}
dir=$(CDPATH= cd "$(dirname "$0")" && pwd)
export ANDROID_I18N_ROOT=/system
export MARBLE_HAL_ROOT=/mnt/marble-hal
exec "$dir/probe-native-camera-stage.sh" "$1" --single-frame 0 --accept-reset-risk
