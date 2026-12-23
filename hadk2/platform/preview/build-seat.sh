#!/bin/sh
set -eu

preview=$(cd "$(dirname "$0")" && pwd)
weston=${1:?Path to the Weston 10.0.1 source required}
output=${2:?Output module path required}
test "$(uname -s)" = Linux
test "$(uname -m)" = aarch64
test -f "$weston/include/libweston/libweston.h"
test -f "$weston/libweston/backend.h"

cc -std=gnu11 -Wall -Wextra -Werror -O2 -fPIC -shared \
    -I"$weston/include" -I"$weston/libweston" -I/usr/include/pixman-1 \
    "$preview/virtual-seat.c" -o "$output"
sha256sum "$output"
