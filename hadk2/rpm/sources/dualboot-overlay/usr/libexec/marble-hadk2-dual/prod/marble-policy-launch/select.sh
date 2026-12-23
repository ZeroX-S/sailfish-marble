#!/bin/sh
# Keep the stock start command as the fallback for any policy admission failure.
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
base=/usr/libexec/marble-hadk2-dual/prod/marble-official/start-android
command=/usr/libexec/marble-hadk2-dual/prod/marble-policy-launch

fallback() {
    printf 'marble_policy=fallback|reason=%s\n' "$1" >&2
    shift
    exec "$base" "$@"
}

[ "$#" = 1 ] && [ "$1" = start ] || fallback arguments "$@"
[ "$(uname -r)" = 7.2.8-marble-hadk2 ] || fallback kernel "$@"
[ "$(id -u)" = 0 ] && [ "$PPID" = 1 ] && [ -n "${NOTIFY_SOCKET:-}" ] || fallback caller "$@"
[ -f /run/marble-hardware ] && [ ! -L /run/marble-hardware ] &&
    [ -f /run/marble-halium/mounted ] || fallback images "$@"
[ ! -e /run/marble-halium/socket/property_service ] &&
    [ ! -L /run/marble-halium/socket/property_service ] &&
    [ "$(lxc-info -n android -sH)" = STOPPED ] || fallback container-state "$@"
printf '%s  %s\n' '30ff02640337c586b8f3d1e39485afe25a12f42b86e68fcd5399e86eef4d9409' "$base" | sha256sum -c - >/dev/null ||
    fallback stock-pin "$@"
printf '%s  %s\n' '167f47405ce7cd1701c18c6890dc04d032e120bb54ed2f05c496e2d490576889' "$command/launcher.sha256" |
    sha256sum -c - >/dev/null &&
    (cd "$command" && sha256sum -c launcher.sha256 >/dev/null) || fallback launcher-pin "$@"
/usr/libexec/marble-hadk2-dual/prod/marble-startup/prepare-graphics.sh verify || fallback graphics "$@"
exec /bin/sh "$command/selected.sh"
