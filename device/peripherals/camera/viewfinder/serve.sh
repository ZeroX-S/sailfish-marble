#!/bin/sh
set -eu
dir=$(CDPATH= cd "$(dirname "$0")" && pwd)
boot=$(cat /proc/sys/kernel/random/boot_id)
export ANDROID_I18N_ROOT=/system
export MARBLE_HAL_ROOT=/mnt/marble-hal
exec "$dir/probe-camera-frames.sh" "$boot" daemon
