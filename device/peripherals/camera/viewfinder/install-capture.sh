#!/bin/sh
# Install from v2, replace an installed v3 bundle, or restore v2.
set -eu
umask 022
bundle=$(CDPATH='' cd "$(dirname "$0")" && pwd)
old=/usr/libexec/marble-camera-viewfinder-v2
new=/usr/libexec/marble-camera-capture-v3
socket=marble-camera-hal.socket
service=marble-camera-hal.service
backend=libgstmarblevideobackend.so
backend_path=/usr/lib64/qt5/plugins/video/declarativevideobackend/$backend
targets="libgstmarblecamera.so:/usr/lib64/gstreamer-1.0/libgstmarblecamera.so
80-marble-camera.conf:/var/lib/environment/nemo/80-marble-camera.conf
$socket:/etc/systemd/system/$socket
$service:/etc/systemd/system/$service
$backend:$backend_path"
case "${1:-}" in --install|--upgrade|--rollback|--dry-run) test "$#" -eq 1 ;; *) exit 2 ;; esac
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
previous=
changed=
from=$old
to=$new
units="$socket $service"
enabled=
active=
swap_links() {
    for pair in $targets; do
        file=${pair%%:*}
        dest=${pair#*:}
        if [ "$file" = "$backend" ] && [ ! -f "$1/integration/$file" ]; then
            if [ -L "$dest" ]; then
                test "$(readlink "$dest")" = "$new/integration/$file" || return 1
                rm "$dest" || return 1
            fi
        else
            rm -f "$dest.marble-camera-new" || return 1
            ln -s "$1/integration/$file" "$dest.marble-camera-new" || return 1
            mv -Tf "$dest.marble-camera-new" "$dest" || return 1
        fi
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
        recovered=yes
        if [ -n "$previous" ] && [ -d "$previous/bundle" ]; then
            rm -rf "$new" && mv -T "$previous/bundle" "$new" || recovered=
        fi
        if [ -n "$recovered" ] && swap_links "$from" && activate "$from"; then
            if [ "$from" = "$old" ]; then rm -rf "$new"; fi
        else
            printf 'marble_camera_capture=failed|recovery=manual|previous=%s\n' "$previous" >&2
        fi
    fi
    if [ -n "$changed" ]; then
        for pair in $targets; do rm -f "${pair#*:}.marble-camera-new"; done
    fi
    if [ -n "$scratch" ]; then rm -rf "$scratch"; fi
    if [ -n "$previous" ]; then rmdir "$previous" || :; fi
    rmdir "$lock"
    exit "$rc"
}
trap cleanup 0
trap 'exit 1' HUP INT TERM
test -d "$old" && test ! -L "$old"
case "$1" in
    --install)
        test ! -e "$new" && test ! -L "$new"
        ;;
    --upgrade|--rollback)
        from=$new
        test -d "$new" && test ! -L "$new"
        (cd "$new" && sha256sum -c SHA256SUMS >/dev/null)
        test -f "$new/v2-enabled" && test -f "$new/v2-active"
        ;;
esac
if [ "$1" = --rollback ]; then to=$old; fi
for pair in $targets; do
    file=${pair%%:*}
    dest=${pair#*:}
    if [ "$file" = "$backend" ] && [ ! -f "$from/integration/$file" ]; then
        test ! -e "$dest" && test ! -L "$dest"
    else
        test "$(readlink "$dest")" = "$from/integration/$file"
    fi
done
for unit in $units; do
    if systemctl is-enabled --quiet "$unit"; then enabled="$enabled $unit"; fi
    if systemctl is-active --quiet "$unit"; then active="$active $unit"; fi
done
v2_enabled=$enabled
v2_active=$active
if [ "$from" = "$new" ]; then
    v2_enabled=$(cat "$new/v2-enabled")
    v2_active=$(cat "$new/v2-active")
    for unit in $v2_enabled $v2_active; do
        case "$unit" in "$socket"|"$service") ;; *) exit 1 ;; esac
    done
fi
if [ "$to" = "$new" ]; then
    test -f "$bundle/integration/$backend"
    scratch=$(mktemp -d /usr/libexec/.marble-camera-capture.XXXXXX)
    cp -R "$bundle/camera" "$bundle/integration" "$bundle/install-capture.sh" \
        "$bundle/rollback-capture.sh" "$bundle/SHA256SUMS" "$scratch/"
    (cd "$scratch" && sha256sum -c SHA256SUMS >/dev/null)
    printf '%s\n' "$v2_enabled" > "$scratch/v2-enabled"
    printf '%s\n' "$v2_active" > "$scratch/v2-active"
    chmod 0755 "$scratch"
    install_enabled="$socket $service"
    install_active="$socket $service"
else
    install_enabled=$v2_enabled
    install_active=$v2_active
fi
changed=yes
systemctl stop $units
systemctl disable $units
if [ "$to" = "$new" ]; then
    if [ "$from" = "$new" ]; then
        previous=$(mktemp -d /usr/libexec/.marble-camera-previous.XXXXXX)
        mv -T "$new" "$previous/bundle"
    fi
    mv -T "$scratch" "$new"
    scratch=
fi
swap_links "$to"
(
    enabled=$install_enabled
    active=$install_active
    activate "$to"
)
changed=
if [ -n "$previous" ]; then rm -rf "$previous/bundle"; fi
case "$1" in
    --rollback)
        rm -rf "$new"
        printf 'marble_camera_capture=rolled-back|release=v2\n'
        ;;
    --upgrade)
        printf 'marble_camera_capture=upgraded|release=v3|prewarm=enabled\n'
        ;;
    --install)
        printf 'marble_camera_capture=installed|release=v3|prewarm=enabled\n'
        ;;
esac
