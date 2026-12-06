#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
set -euo pipefail
umask 077
here=$(cd -- "$(dirname -- "$0")" && pwd -P)
source "$here/host-common.sh"
usage() {
    cat <<'HELP'
usage: restore-android.sh --images BACKUP_DIR [--serial SERIAL] [--dry-run|--apply]

Provide boot.img, vendor_boot.img, dtbo.img and vbmeta.img from the original
Android slot together with SHA256SUMS. Dry-run checks local files. Apply verifies
the unlocked marble and active-slot partition sizes before flashing.
HELP
}
images=
serial=
apply=no
while (( $# )); do
    case "$1" in
        --images|--serial)
            (( $# >= 2 )) || fail "Missing value for $1."
            if [[ $1 == --images ]]; then images=$2; else serial=$2; fi
            shift 2 ;;
        --dry-run) apply=no; shift ;;
        --apply) apply=yes; shift ;;
        --help|-h) usage; exit 0 ;;
        *) fail "Unknown option $1." ;;
    esac
done
[[ -n $images ]] || fail 'Provide --images BACKUP_DIR.'
[[ $images == /* ]] || images=$PWD/$images
order=(vendor_boot dtbo vbmeta boot)
if [[ $apply == no ]]; then
    python3 "$here/host-preflight.py" android "$images"
    printf 'Dry-run passed. Apply will flash four Android images to the current slot.\n'
    exit 0
fi
validate_serial
command -v fastboot >/dev/null || fail 'Android fastboot is required.'
validate_marble_fastboot
slot=$(fastboot_var current-slot) || fail 'Could not read the active slot.'
case "$slot" in a|b) ;; *) fail 'Active slot must be a or b.' ;; esac
temp=$(mktemp -d "${TMPDIR:-/tmp}/marble-android.XXXXXXXX")
trap 'rm -rf -- "$temp"' EXIT
trap 'exit 1' HUP INT TERM
for part in "${order[@]}"; do
    size=$(fastboot_var "partition-size:${part}_$slot") || fail "Cannot read ${part}_$slot size."
    printf '%s %s\n' "$part" "$size" >> "$temp/sizes"
    cp -- "$images/$part.img" "$temp/$part.img"
done
cp -- "$images/SHA256SUMS" "$temp/SHA256SUMS"
python3 "$here/host-preflight.py" android "$temp" "$temp/sizes"
[[ $(fastboot_var current-slot) == "$slot" ]] || fail 'Active slot changed during preflight.'
for part in "${order[@]}"; do
    fastboot -s "$serial" flash "${part}_$slot" "$temp/$part.img" ||
        fail "Flash failed for ${part}_$slot. Stay in fastboot and verify the backup before retrying."
done
cat <<GUIDANCE
Android images restored to slot $slot. Use the bootloader menu to enter Android
Recovery and select Factory data reset / Format data. This erases Sailfish and
all files in userdata. Reboot into Android after Recovery reports success.
GUIDANCE
