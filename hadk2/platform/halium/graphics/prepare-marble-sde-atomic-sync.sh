#!/bin/sh
# Prepare a private libdrm copy for the Marble Halium compositor.
set -eu

[ "$#" = 2 ] || exit 2
stock=$1
output=$2
[ ! -e "$output" ] && [ ! -L "$output" ]
printf '%s  %s\n' 3c45841c1dc9516d6ac526a4f3174a18b3a7a9f4010cd61e003b3643e227e54e \
    "$stock" | sha256sum -c -

pending=$(mktemp "${output}.XXXXXXXX")
trap 'rm -f -- "$pending"' EXIT
trap 'exit 1' HUP INT TERM
cat -- "$stock" > "$pending"

# At 0x12868 replace "mov w22, w2" with "and w22, w2, #0xfffffdff".
# Clearing NONBLOCK prevents a busy commit from triggering a Composer flush.
printf '\126\170\026\022' | dd of="$pending" bs=1 seek="$((0x12868))" conv=notrunc status=none
printf '%s  %s\n' 0ab5021a57b6a1e1b5ca8d5fbeb6632c509315101cd00f4d017fb9f243b55e3f \
    "$pending" | sha256sum -c -
chmod 0644 "$pending"
ln -T -- "$pending" "$output"
