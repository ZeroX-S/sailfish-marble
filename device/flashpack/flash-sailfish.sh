#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
set -euo pipefail
here=$(cd -- "$(dirname -- "$0")" && pwd -P)
source "$here/host-common.sh"
usage() {
    cat <<'HELP'
usage: flash-sailfish.sh --zip FILE [--mode sideload|fastboot-boot-recovery]
       [--recovery IMG] [--serial SERIAL] [--pull-efs NEW_DIRECTORY]
       [--dry-run|--apply]

Dry-run verifies local inputs without contacting a device. Apply formats userdata
through the installer. Back up Android data and keep a private EFS copy before use.
HELP
}
mode=sideload
apply=no
serial=
zip=
recovery=
efs=
while (( $# )); do
    case "$1" in
        --zip|--mode|--recovery|--serial|--pull-efs)
            (( $# >= 2 )) || fail "Missing value for $1."
            case "$1" in
                --zip) zip=$2 ;;
                --mode) mode=$2 ;;
                --recovery) recovery=$2 ;;
                --serial) serial=$2 ;;
                --pull-efs) efs=$2 ;;
            esac
            shift 2 ;;
        --dry-run) apply=no; shift ;;
        --apply) apply=yes; shift ;;
        --help|-h) usage; exit 0 ;;
        *) fail "Unknown option $1." ;;
    esac
done
[[ -n $zip ]] || fail 'Provide --zip FILE.'
[[ $zip == /* ]] || zip=$PWD/$zip
case "$mode" in
    sideload) [[ -z $recovery ]] || fail '--recovery is only used with fastboot-boot-recovery.' ;;
    fastboot-boot-recovery)
        [[ -n $recovery ]] || fail 'Provide --recovery IMG.'
        [[ $recovery == /* ]] || recovery=$PWD/$recovery
        python3 "$here/host-preflight.py" recovery "$recovery" ;;
    *) fail 'Unknown flashing mode.' ;;
esac
python3 "$here/host-preflight.py" zip "$zip"
if [[ -n $efs ]]; then
    [[ $efs == /* ]] || efs=$PWD/$efs
    [[ ! -e $efs && ! -L $efs && -d $(dirname -- "$efs") ]] || fail 'EFS destination must be a new directory.'
fi
if [[ $apply == no ]]; then
    printf 'Dry-run passed for %s. Apply requires an exact serial and will format userdata.\n' "$mode"
    exit 0
fi
validate_serial
command -v adb >/dev/null || fail 'Android adb is required.'
adb_state() {
    adb devices | awk -v serial="$serial" '$1 == serial {print $2; n++} END {if (n > 1) exit 1}'
}
pull_efs() {
    local state=$1 temp
    case "$state" in recovery|device) ;; *) fail 'EFS pull requires Recovery with an adb shell before sideload.' ;; esac
    umask 077
    mkdir -m 0700 -- "$efs" || fail 'Could not reserve the EFS destination.'
    temp=$efs/staged
    if ! adb -s "$serial" pull -a /var/lib/marble-efs-approved-backup "$temp" ||
        ! python3 "$here/host-preflight.py" efs "$temp"; then
        rm -rf -- "$temp"
        rmdir -- "$efs"
        fail 'Could not copy a complete verified EFS backup.'
    fi
    printf 'Verified private EFS backup saved under %s.\n' "$temp"
    efs=
}

if [[ $mode == fastboot-boot-recovery ]]; then
    command -v fastboot >/dev/null || fail 'Android fastboot is required.'
    validate_marble_fastboot
    fastboot -s "$serial" boot "$recovery"
    printf 'Select ADB Sideload in Recovery. Waiting up to 180 seconds.\n' >&2
    for (( attempt=0; attempt<90; ++attempt )); do
        state=$(adb_state)
        if [[ -n $efs && ( $state == recovery || $state == device ) ]]; then
            pull_efs "$state"
        fi
        [[ $state != sideload ]] || break
        sleep 2
    done
else
    state=$(adb_state)
    if [[ -n $efs ]]; then
        pull_efs "$state"
        printf 'Select ADB Sideload in Recovery. Waiting up to 180 seconds.\n' >&2
        for (( attempt=0; attempt<90; ++attempt )); do
            state=$(adb_state)
            [[ $state != sideload ]] || break
            sleep 2
        done
    fi
fi
[[ $state == sideload && -z $efs ]] ||
    fail 'The specified serial must be in Recovery sideload with any requested EFS backup completed.'
adb -s "$serial" sideload "$zip"
printf 'Sideload transferred. Check Recovery for the install completion receipt before rebooting.\n'
