#!/bin/sh
set -eu
[ "$(cat /proc/sys/kernel/random/boot_id)" = 717ffe79-92d6-44ea-80ed-e52a7fd3abc7 ]
f=/run/marble-unit-proof.XXDr41Nn
[ "$(stat -c %u:%g:%a "$f")" = 0:0:700 ] && [ ! -L "$f" ] ||exit 43
rmdir "$f"
[ ! -e "$f" ]
echo 'empty_fixture_removed=1'
