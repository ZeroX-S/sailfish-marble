# SPDX-License-Identifier: GPL-2.0-or-later
# Sourced by the Bash host helpers.
fail() { printf 'Error: %s\n' "$*" >&2; exit 1; }

validate_serial() {
    [[ $serial =~ ^[A-Za-z0-9._:-]+$ && $serial != -* ]] ||
        fail 'Provide the exact adb or fastboot serial with --serial.'
}

fastboot_var() {
    local key=$1 reply
    if ! reply=$(fastboot -s "$serial" getvar "$key" 2>&1); then
        printf '%s\n' "$reply" >&2
        return 1
    fi
    printf '%s\n' "$reply" | awk -v key="$key" '
        {gsub(/\r/, ""); sub(/^\(bootloader\)[[:space:]]*/, "")}
        index($0, key ":") == 1 {
            value=substr($0, length(key)+2)
            sub(/^[[:space:]]*/, "", value); sub(/[[:space:]]*$/, "", value)
            print value; n++
        }
        END {exit n != 1}
    '
}

validate_marble_fastboot() {
    local product unlocked
    product=$(fastboot_var product) || fail 'Could not read fastboot product.'
    [[ $product == marble ]] || fail 'Fastboot product is not marble.'
    unlocked=$(fastboot_var unlocked) || fail 'Could not verify bootloader unlock.'
    [[ $unlocked == yes || $unlocked == true ]] || fail 'Bootloader must already be unlocked.'
}
