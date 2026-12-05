#!/bin/sh
set -eu
cd -P "$(dirname "$0")"
case "$#:${1-}" in 0:|1:--dry-run) ;; *) exit 2 ;; esac
sha256sum -c SHA256SUMS >/dev/null
p=/usr/libexec/marble-fingerprint
test -f "$p/OTA-SHA256SUMS" && test ! -L "$p"
grep -q '  system_ext/bin/hwservicemanager$' "$p/OTA-SHA256SUMS"
for f in gatekeeper fp-runtime startup-log run-hal ssd-view OTA-SHA256SUMS FW-SHA256SUMS hal.properties; do
    test -f "$p/$f" && test ! -L "$p/$f"
done
[ "${1:-}" != --dry-run ] || { echo 'Verified installed v3 layout and pack digests'; exit 0; }
test "$(id -u)" = 0
for unit in marble-fp-hal sailfish-fpd; do
    case "$(systemctl show -p ActiveState --value "$unit")" in inactive|failed) ;; *) echo "Stop $unit before installation" >&2; exit 1 ;; esac
done
stage=$(mktemp -d "$p/.v3-fix.XXXXXX")
trap 'rm -rf "$stage"' 0
for f in gatekeeper gatekeeper-status fp-runtime startup-log run-hal ssd-view; do install -m 0755 "payload/$f" "$stage/$f"; done
for f in OTA-SHA256SUMS FW-SHA256SUMS GK-PROBE-SHA256SUMS hal.properties; do install -m 0644 "payload/$f" "$stage/$f"; done
for f in "$stage"/*; do mv -f "$f" "$p/"; done
state=/var/lib/marble-fingerprint
cache=$state/sailfish-fpd/password-handle-100000
if [ ! -L "$state" ] && [ ! -L "$state/sailfish-fpd" ] &&
   [ ! -L "$cache" ] && [ -f "$cache" ] && [ ! -s "$cache" ]; then
    rm -f "$cache"
fi
echo 'Installed Marble fingerprint v3 fix'
