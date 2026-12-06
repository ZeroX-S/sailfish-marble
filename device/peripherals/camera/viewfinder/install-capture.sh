#!/bin/sh
# Upgrade the installed v2 (including the P6 hardening update).
set -eu
umask 022
bundle=$(CDPATH='' cd "$(dirname "$0")" && pwd)
old=/usr/libexec/marble-camera-viewfinder-v2
new=/usr/libexec/marble-camera-capture-v3
socket=marble-camera-hal.socket
service=marble-camera-hal.service
targets="libgstmarblecamera.so:/usr/lib64/gstreamer-1.0/libgstmarblecamera.so
80-marble-camera.conf:/var/lib/environment/nemo/80-marble-camera.conf
$socket:/etc/systemd/system/$socket
$service:/etc/systemd/system/$service"
case "${1:-}" in --install|--rollback|--dry-run) test "$#" -eq 1 ;; *) exit 2 ;; esac
(cd "$bundle" && sha256sum -c SHA256SUMS >/dev/null)
(cd "$bundle/camera" && sha256sum -c SHA256SUMS >/dev/null)
if [ "$1" = --dry-run ]; then
    printf 'marble_camera_capture=verified|mode=dry-run\n'
    exit 0
fi
test "$(id -u)" -eq 0
grep -Fxq VERSION_ID=5.3.0.22 /etc/sailfish-release
grep -Fxq ID=sailfishos /etc/sailfish-release
lock=/run/marble-camera-viewfinder-install.lock
mkdir -m 0700 "$lock"
scratch=
changed=
from=$old
to=$new
units="$socket $service"
enabled=
active=
swap_links() {
    for pair in $targets; do
        dest=${pair#*:}
        rm -f "$dest.marble-camera-new" || return
        ln -s "$1/integration/${pair%%:*}" "$dest.marble-camera-new" || return
        mv -Tf "$dest.marble-camera-new" "$dest" || return
    done
}
activate() {
    systemctl daemon-reload || return
    for unit in $enabled; do systemctl enable "$1/integration/$unit" || return; done
    if [ -n "$active" ]; then systemctl start $active; fi
}
cleanup() {
    rc=$?
    trap - 0
    if [ -n "$changed" ]; then
        systemctl stop $units || :
        systemctl disable $units || :
        if swap_links "$from" && activate "$from"; then
            if [ "$from" = "$old" ]; then rm -rf "$new"; fi
        else
            printf 'marble_camera_capture=failed|recovery=manual\n' >&2
        fi
    fi
    if [ -n "$scratch" ]; then rm -rf "$scratch"; fi
    rmdir "$lock"
    exit "$rc"
}
trap cleanup 0
trap 'exit 1' HUP INT TERM
test -d "$old" && test ! -L "$old"
if [ "$1" = --rollback ]; then
    from=$new
    to=$old
    test -d "$new" && test ! -L "$new"
    (cd "$new" && sha256sum -c SHA256SUMS >/dev/null)
    cmp "$bundle/SHA256SUMS" "$new/SHA256SUMS"
    test -f "$new/v2-enabled" && test -f "$new/v2-active"
else
    test ! -e "$new" && test ! -L "$new"
fi
for pair in $targets; do
    test "$(readlink "${pair#*:}")" = "$from/integration/${pair%%:*}"
done
for unit in $units; do
    if systemctl is-enabled --quiet "$unit"; then enabled="$enabled $unit"; fi
    if systemctl is-active --quiet "$unit"; then active="$active $unit"; fi
done
if [ "$1" = --install ]; then
    scratch=$(mktemp -d /usr/libexec/.marble-camera-capture.XXXXXX)
    cp -R "$bundle/camera" "$bundle/integration" "$bundle/install-capture.sh" \
        "$bundle/rollback-capture.sh" "$bundle/SHA256SUMS" "$scratch/"
    (cd "$scratch" && sha256sum -c SHA256SUMS >/dev/null)
    printf '%s\n' "$enabled" > "$scratch/v2-enabled"
    printf '%s\n' "$active" > "$scratch/v2-active"
    chmod 0755 "$scratch"
    mv -T "$scratch" "$new"
    scratch=
    # Preserve explicitly enabled existing units and ensure v3 is prewarmed.
    install_enabled="$socket $service"
    install_active="$socket $service"
else
    install_enabled=$(cat "$new/v2-enabled")
    install_active=$(cat "$new/v2-active")
    for unit in $install_enabled $install_active; do
        case "$unit" in "$socket"|"$service") ;; *) exit 1 ;; esac
    done
fi
changed=yes
systemctl stop $units
systemctl disable $units
swap_links "$to"
(
    enabled=$install_enabled
    active=$install_active
    activate "$to"
)
changed=
if [ "$1" = --rollback ]; then
    rm -rf "$new"
    printf 'marble_camera_capture=rolled-back|release=v2\n'
else
    printf 'marble_camera_capture=installed|release=v3|prewarm=enabled\n'
fi
