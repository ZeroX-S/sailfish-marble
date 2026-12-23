#!/bin/sh
set -eu
fail=0
for nv in halium-hwc2-session:57 halium-official-std:20 hadk2-dualboot:11 volume-keys:5 halium-cover-alpha:56.11; do
    pkg=adaptation-marble-${nv%:*}
    release=${nv#*:}
    actual=$(rpm -q "$pkg")
    expected="$pkg-0.1-$release.aarch64"
    printf '%s\n' "$actual"
    [ "$actual" = "$expected" ] || fail=1
    report=$(rpm -V "$pkg" 2>&1) && status=0 || status=$?
    if [ "$status" = 0 ] && [ -z "$report" ]; then
        printf 'rpm -V %s: clean\n' "$pkg"
    elif [ "$pkg" = adaptation-marble-halium-hwc2-session ] &&
         [ "$(printf '%s' "$report" | tr -s ' ')" = 'missing /usr/lib/systemd/system/marble-halium-development.target.wants/marble-halium-hwc2-session.service' ]; then
        printf 'rpm -V %s: baseline exception only\n%s\n' "$pkg" "$report"
    elif [ "$pkg" = adaptation-marble-halium-official-std ] &&
         [ "$(printf '%s' "$report" | tr -s ' ')" = '.......T. /usr/share/ssu/board-mappings.d/10-marble.ini' ] &&
         rpm -V --nomtime "$pkg"; then
        printf 'rpm -V %s: SSU board mapping mtime only (digest and other metadata clean)\n%s\n' "$pkg" "$report"
    else
        printf 'rpm -V %s: failed (%s)\n%s\n' "$pkg" "$status" "$report"
        fail=1
    fi
done
exit "$fail"
