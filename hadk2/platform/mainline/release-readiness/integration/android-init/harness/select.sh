#!/bin/sh
# The regular boot path remains the official launcher. Selection is explicit.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
base=/usr/libexec/marble-official/start-android
command=/usr/libexec/marble-policy-launch
case "${1:-start}" in
 stop) exec "$base" stop;;
 start) ;;
 *)exit 2;;
esac
[ "$#" -le 1 ] ||exit 2
selected=$(awk -f "$command/select.awk" /proc/cmdline) ||exit 41
case "$selected" in
 original) exec "$base" "$@";;
 candidate)
    [ "$(uname -r)" = 7.2.8-marble-hadk2 ] ||exit 42
    [ "$(id -u)" = 0 ] && [ -f /run/marble-hardware ] && [ ! -L /run/marble-hardware ] ||exit 42
    [ -n "${NOTIFY_SOCKET:-}" ] && [ "$PPID" = 1 ] ||exit 43
    echo "30ff02640337c586b8f3d1e39485afe25a12f42b86e68fcd5399e86eef4d9409  $base" |sha256sum -c - >/dev/null
    (cd "$command"; sha256sum -c launcher.sha256 >/dev/null)
    /usr/libexec/marble-startup/prepare-graphics.sh verify
    exec /bin/sh "$command/selected.sh" start;;
 *)exit 44;;
esac
