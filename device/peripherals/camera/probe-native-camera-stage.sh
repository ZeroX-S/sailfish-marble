#!/bin/sh
set -e

usage()
{
    printf '%s\n' "usage: $0 EXPECTED_BOOT_ID [--single-frame CAMERA_ID --accept-reset-risk]" >&2
    exit 2
}

[ "$#" -eq 1 ] || [ "$#" -eq 4 ] || usage
expected_boot=$1
capture=no
camera_id=
if [ "$#" -eq 4 ]; then
    [ "$2" = --single-frame ] && [ "$4" = --accept-reset-risk ] || usage
    case "$3" in 0|1) camera_id=$3 ;; *) usage ;; esac
    capture=yes
fi

[ "$(id -u)" -eq 0 ]
test "$(cat /proc/sys/kernel/random/boot_id)" = "$expected_boot"
grep -Fxq ID=sailfishos /etc/sailfish-release
grep -Fqx VERSION_ID=5.3.0.22 /etc/sailfish-release
test "$(uname -r)" = 5.10.245-gki-g992742f9cdcc

bundle=$(CDPATH='' cd "$(dirname "$0")" && pwd)
pack=$(dirname "$bundle")
(cd "$pack" && sha256sum -c SHA256SUMS >/dev/null)

hal=${MARBLE_HAL_ROOT:-}
if [ -z "$hal" ]; then hal=/mnt/marble-hal; fi
test -d "$hal/vendor" -a -d "$hal/system_ext"
if [ -d "$hal/system/system/lib64" ]; then system_root=$hal/system/system; else system_root=$hal/system; fi
test -d "$system_root/lib64"
test -s "$hal/vendor/firmware/CAMERA_ICP.mdt"

mount_is_read_only()
{
    awk -v wanted="$1" '
        $2 == wanted {
            n = split($4, options, ",")
            for (i = 1; i <= n; ++i) if (options[i] == "ro") found = 1
        }
        END { exit !found }
    ' /proc/mounts
}
mount_is_read_only "$hal/vendor"
mount_is_read_only "$hal/system_ext"
if [ "$system_root" = "$hal/system/system" ]; then
    mount_is_read_only "$hal/system"
else
    mount_is_read_only "$system_root"
fi

slpi_running=
for path in /sys/class/remoteproc/remoteproc*; do
    [ -r "$path/name" ] && [ -r "$path/state" ] || continue
    name=$(cat "$path/name")
    case "$name" in *slpi*|*SLPI*)
        test "$(cat "$path/state")" = running
        slpi_running=yes
        ;;
    esac
done
[ "$slpi_running" = yes ]
ipcrtr=
for path in /sys/bus/rpmsg/devices/*IPCRTR*; do
    [ -d "$path" ] || continue
    ipcrtr=$path
    break
done
[ -n "$ipcrtr" ]
systemctl is-active --quiet marble-sscrpcd.service
systemctl is-active --quiet sensorfwd.service

printf 'marble_camera_preflight=ready|hal_mounts=read-only|slpi=running|ipcrtr=present|sensor_service=active\n'
printf 'marble_camera_coexistence=observed|lipstick_pid=%s|pulse_pid=%s\n' \
    "$(pidof lipstick 2>/dev/null || printf none)" \
    "$(pidof pulseaudio 2>/dev/null || printf none)"

export MARBLE_HAL_ROOT=$hal
runtime=$bundle
if [ -f "$bundle/viewfinder.release" ]; then runtime=/usr/libexec/marble-camera-suspend-v1/camera; fi
"$runtime/probe-native-camera-kernel.sh" "$expected_boot"
"$runtime/probe-native-camera-provider.sh" "$expected_boot"
"$bundle/probe-camera-frames.sh" "$expected_boot" configure 0
"$bundle/probe-camera-frames.sh" "$expected_boot" configure 1
printf 'marble_camera_stage=ready|stages=kernel,provider,configure-close|ids=0-6|configured=0,1\n'

if [ "$capture" = yes ]; then
    "$bundle/probe-camera-frame-traced.sh" "$expected_boot" "$camera_id" \
        --single-frame --accept-reset-risk
fi
