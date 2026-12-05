#!/bin/sh
set -eu
cd -P "$(dirname "$0")"
case "$#:${1-}" in 0:|1:--dry-run) ;; *) exit 2 ;; esac
sha256sum -c SHA256SUMS >/dev/null
grep -Fxq ID=sailfishos /etc/sailfish-release
grep -Fxq VERSION_ID=5.3.0.22 /etc/sailfish-release
p=/usr/libexec/marble-fingerprint
unit=/usr/lib/systemd/system/marble-fp-hal.service
test -d "$p" && test ! -L "$p"
test -f "$unit" && test ! -L "$unit"
cmp -s payload/OTA-BASE-SHA256SUMS "$p/OTA-SHA256SUMS" ||
    cmp -s payload/OTA-SHA256SUMS "$p/OTA-SHA256SUMS"
cmp -s payload/FW-SHA256SUMS "$p/FW-SHA256SUMS"
for f in gatekeeper fp-runtime startup-log servicemanager run-hal ssd-view stop-trial OTA-SHA256SUMS FW-SHA256SUMS hal.properties; do
    test -f "$p/$f" && test ! -L "$p/$f" || exit 1
done
[ "${1:-}" != --dry-run ] || { echo 'Verified installed v3 layout and fix2 pack digests'; exit 0; }
test "$(id -u)" = 0
exec 9>/run/marble-fingerprint-v3.lock
flock -n 9 || { echo 'Another fingerprint installer is running' >&2; exit 1; }
for service in marble-fp-hal sailfish-fpd; do
    case "$(systemctl show -p ActiveState --value "$service")" in inactive|failed) ;; *) echo "Stop $service before installation" >&2; exit 1 ;; esac
done
stage=$(mktemp -d "$p/.v3-fix2.XXXXXX")
unit_stage=
trap 'rm -rf "$stage"; if [ -n "$unit_stage" ]; then rm -f "$unit_stage"; fi' 0
trap 'exit 1' HUP INT TERM
for f in gatekeeper gatekeeper-status fp-runtime startup-log servicemanager keymint-init run-hal ssd-view stop-trial; do
    install -m 0755 "payload/$f" "$stage/$f"
done
for f in GK-PROBE-SHA256SUMS OTA-SHA256SUMS hal.properties; do install -m 0644 "payload/$f" "$stage/$f"; done
unit_stage=$(mktemp "${unit}.XXXXXX")
install -m 0644 payload/marble-fp-hal.service "$unit_stage"
for f in "$stage"/*; do mv -fT "$f" "$p/${f##*/}"; done
mv -fT "$unit_stage" "$unit"
systemctl daemon-reload
state=/var/lib/marble-fingerprint
cache=$state/sailfish-fpd/password-handle-100000
if [ ! -L "$state" ] && [ ! -L "$state/sailfish-fpd" ] &&
   [ ! -L "$cache" ] && [ -f "$cache" ] && [ ! -s "$cache" ]; then
    rm -f "$cache"
fi
echo 'Installed Marble fingerprint v3 fix2'
