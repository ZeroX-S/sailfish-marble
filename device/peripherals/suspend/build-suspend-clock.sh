#!/bin/sh
set -eu

test "$#" -eq 1
output=$1
case "$output" in /var/lib/marble-hadk/build-camera-suspend/*) ;; *) exit 2 ;; esac
mkdir -p "$(dirname "$output")"
cc -O2 -Wall -Wextra -Werror -static \
    "$(dirname "$0")/probe-marble-suspend-clock.c" -o "$output"
chmod 0755 "$output"
printf 'marble_suspend_clock=ready|binary=%s\n' "$output"
