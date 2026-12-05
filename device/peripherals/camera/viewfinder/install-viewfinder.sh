#!/bin/sh
set -eu
umask 022
dir=$(CDPATH= cd "$(dirname "$0")" && pwd)
prefix=/usr/libexec/marble-camera-viewfinder-v2
previous=/usr/libexec/marble-camera-viewfinder-v1
socket=marble-camera-hal.socket
service=marble-camera-hal.service
base=/usr/libexec/marble-camera-suspend-v1/camera
mode=${1:-}
[ "$#" -eq 1 ] || exit 2
case $mode in --dry-run|--install|--rollback) ;; *) exit 2;; esac
cd "$dir"
sha256sum -c SHA256SUMS >/dev/null
# Link targets and package-owned directories are recorded once for rollback.
targets='libgstmarblecamera.so:/usr/lib64/gstreamer-1.0/libgstmarblecamera.so
80-marble-camera.conf:/var/lib/environment/nemo/80-marble-camera.conf
marble-camera-hal.socket:/etc/systemd/system/marble-camera-hal.socket
marble-camera-hal.service:/etc/systemd/system/marble-camera-hal.service'
if [ "$mode" = --dry-run ]; then
    printf 'marble_viewfinder=verified|mode=dry-run|prefix=%s\n%s\n' "$prefix" "$targets"
    exit 0
fi
test "$(id -u)" -eq 0
grep -Fxq ID=sailfishos /etc/sailfish-release
grep -Fxq VERSION_ID=5.3.0.22 /etc/sailfish-release
lock=/run/marble-camera-viewfinder-install.lock
mkdir -m 0700 "$lock"
tmp=
created=
migrating=
old_tree=
enabled_units=
active_units=
keep=no
new_rpms=
rpm_started=
restore_links() {
    for pair in $targets; do
        source=$prefix/integration/${pair%%:*}
        dest=${pair#*:}
        if [ "$(readlink "$dest")" = "$source" ]; then rm -f "$dest"; fi
    done
    while read -r dest source; do
        [ -n "$dest" ] || continue
        if [ "$(readlink "$dest")" != "$source" ]; then ln -s "$source" "$dest"; fi
    done < "$prefix/previous-links"
}
restore_socket() {
    systemctl daemon-reload
    if grep -qx enabled "$prefix/previous-socket"; then systemctl enable "$socket"; fi
    if grep -qx active "$prefix/previous-socket"; then systemctl start "$socket"; fi
}
copy_bundle() {
    cp -R camera integration client-rpms SHA256SUMS install-viewfinder.sh rollback-viewfinder.sh "$tmp/"
    if [ -d evidence ]; then cp -R evidence "$tmp/"; fi
    (cd "$tmp" && sha256sum -c SHA256SUMS >/dev/null)
}
cleanup() {
    if [ -n "$old_tree" ]; then
        if [ "$keep" = no ]; then
            systemctl stop "$service" "$socket" || :
            if [ -d "$old_tree/installed" ]; then
                rm -rf "$prefix"
                mv "$old_tree/installed" "$prefix"
            fi
            systemctl disable "$service" "$socket" || :
            for pair in $targets; do
                dest=${pair#*:}
                if [ ! -L "$dest" ]; then ln -s "$prefix/integration/${pair%%:*}" "$dest"; fi
            done
            systemctl daemon-reload
            if [ -n "$enabled_units" ]; then systemctl enable $enabled_units; fi
            if [ -n "$active_units" ]; then systemctl start $active_units; fi
        fi
        rm -rf "$old_tree"
    fi
    if [ "$keep" = no ] && [ -n "$created" ]; then
        if [ -n "$migrating" ]; then
            systemctl stop "$socket" "$service" || :
            systemctl disable "$socket" "$service" || :
        fi
        restore_links
        restore_socket
        rm -rf "$prefix"
    fi
    if [ "$keep" = no ] && [ -n "$rpm_started" ]; then
        set --
        for pkg in $new_rpms; do
            if rpm -q "$pkg" >/dev/null 2>&1; then set -- "$@" "$pkg"; fi
        done
        if [ "$#" -gt 0 ]; then rpm -e "$@"; fi
    fi
    if [ -n "$tmp" ]; then rm -rf "$tmp"; fi
    rmdir "$lock"
}
trap cleanup 0
trap 'exit 1' HUP INT TERM
policy=/etc/dbus-1/system.d/90-marble-ohm-policy.conf
policy_file=90-marble-ohm-policy.conf
manager_ready=no
if [ "$mode" = --install ]; then
    owner=$(gdbus call --system --dest org.freedesktop.DBus --object-path /org/freedesktop/DBus \
        --method org.freedesktop.DBus.NameHasOwner org.maemo.resource.manager 2>/dev/null || :)
    if [ "$owner" = '(true,)' ]; then manager_ready=yes; fi
    if [ "$manager_ready" = no ]; then
        if [ -e "$policy" ] || [ -L "$policy" ]; then
            cmp "$dir/integration/$policy_file" "$policy"
        else
            targets="$targets $policy_file:$policy"
        fi
    fi
elif [ "$(readlink "$policy")" = "$prefix/integration/$policy_file" ]; then
    targets="$targets $policy_file:$policy"
fi
if [ "$mode" = --rollback ]; then
    [ -d "$prefix" ] && [ ! -L "$prefix" ] || exit 1
    (cd "$prefix" && sha256sum -c SHA256SUMS >/dev/null)
    cmp SHA256SUMS "$prefix/SHA256SUMS"
    for pair in $targets; do
        test "$(readlink "${pair#*:}")" = "$prefix/integration/${pair%%:*}"
    done
    set --
    while IFS= read -r pkg; do
        [ -n "$pkg" ] || continue
        rpm -q "$pkg" >/dev/null
        set -- "$@" "$pkg"
    done < "$prefix/added-rpms"
    if [ "$#" -gt 0 ]; then rpm -e --test "$@"; fi
    systemctl stop "$socket" "$service"
    systemctl disable "$socket" "$service"
    if [ "$#" -gt 0 ]; then rpm -e "$@"; fi
    restore_links
    case " $targets " in *" $policy_file:$policy "*) systemctl reload dbus.service ;; esac
    restore_socket
    rm -rf "$prefix"
    printf 'marble_viewfinder=removed\n'
    exit 0
fi
(cd "$base" && sha256sum -c SHA256SUMS >/dev/null)
test -r /usr/lib64/gstreamer-1.0/libgstcamerabin.so
if [ -e "$prefix" ] || [ -L "$prefix" ]; then
    # Refresh a sealed v2 already installed on the handset. The original
    # rollback records still describe the system before v2 was installed.
    test -d "$prefix" && test ! -L "$prefix"
    (cd "$prefix" && sha256sum -c SHA256SUMS >/dev/null)
    for pair in $targets; do
        test "$(readlink "${pair#*:}")" = "$prefix/integration/${pair%%:*}"
    done
    diff -qr "$prefix/client-rpms" "$dir/client-rpms"
    tmp=$(mktemp -d /usr/libexec/.marble-camera-viewfinder.XXXXXX)
    copy_bundle
    for record in added-rpms previous-links previous-socket; do
        cp -p "$prefix/$record" "$tmp/"
    done
    for unit in "$socket" "$service"; do
        if systemctl is-enabled --quiet "$unit"; then enabled_units="$enabled_units $prefix/integration/$unit"; fi
        if systemctl is-active --quiet "$unit"; then active_units="$active_units $unit"; fi
    done
    old_tree=$(mktemp -d /usr/libexec/.marble-camera-viewfinder-old.XXXXXX)
    systemctl stop "$service" "$socket"
    chmod 0755 "$tmp"
    mv "$prefix" "$old_tree/installed"
    mv "$tmp" "$prefix"
    tmp=
    systemctl daemon-reload
    systemctl enable --now "$prefix/integration/$socket" "$prefix/integration/$service"
    systemctl is-enabled --quiet "$service"
    keep=yes
    printf 'marble_viewfinder=updated|socket=enabled|prewarm=enabled\n'
    exit 0
fi
tmp=$(mktemp -d /usr/libexec/.marble-camera-viewfinder.XXXXXX)
: > "$tmp/previous-links"
: > "$tmp/previous-socket"
for pair in $targets; do
    dest=${pair#*:}
    test -d "${dest%/*}"
    if [ -e "$dest" ] || [ -L "$dest" ]; then
        prior=$(readlink "$dest")
        case ${pair%%:*} in
            libgstmarblecamera.so|80-marble-camera.conf|marble-camera-hal.socket)
                test "$prior" = "$previous/integration/${pair%%:*}"
                printf '%s %s\n' "$dest" "$prior" >> "$tmp/previous-links" ;;
            *) exit 1 ;;
        esac
    fi
done
if [ -s "$tmp/previous-links" ]; then
    (cd "$previous" && sha256sum -c SHA256SUMS >/dev/null)
    systemctl is-enabled --quiet "$socket" && echo enabled >> "$tmp/previous-socket"
    systemctl is-active --quiet "$socket" && echo active >> "$tmp/previous-socket"
fi
copy_bundle
set --
: > "$tmp/added-rpms"
for file in "$dir"/client-rpms/*.rpm; do
    case ${file##*/} in
        libdres-*|libprolog-*|ohm-*|policy-settings-*|prolog-*|swi-prolog-*)
            [ "$manager_ready" = no ] || continue ;;
    esac
    name=$(rpm -qp --qf '%{NAME}' "$file")
    nevra=$(rpm -qp --qf '%{NAME}-%{VERSION}-%{RELEASE}.%{ARCH}' "$file")
    if rpm -q "$name" >/dev/null 2>&1; then
        rpm -q "$nevra" >/dev/null
    else
        set -- "$@" "$file"
        new_rpms="$new_rpms $nevra"
        printf '%s\n' "$nevra" >> "$tmp/added-rpms"
    fi
done
if [ "$#" -gt 0 ]; then
    rpm -i --test "$@"
    rpm_started=yes
    rpm -i "$@"
fi
test -x /usr/bin/jolla-camera
test -r /usr/lib64/qt5/plugins/mediaservice/libgstcamerabin.so
chmod 0755 "$tmp"
mv "$tmp" "$prefix"
tmp=
created=yes
if [ -s "$prefix/previous-links" ]; then
    systemctl stop "$socket"
    systemctl stop 'marble-camera-hal@*.service'
    systemctl disable "$socket"
    while read -r dest source; do
        if [ -e "$dest" ] || [ -L "$dest" ]; then
            test "$(readlink "$dest")" = "$source"
            rm "$dest"
        fi
    done < "$prefix/previous-links"
fi
for pair in $targets; do ln -s "$prefix/integration/${pair%%:*}" "${pair#*:}"; done
case " $targets " in *" $policy_file:$policy "*) systemctl reload dbus.service ;; esac
systemctl daemon-reload
migrating=yes
systemctl enable --now "$prefix/integration/$socket" "$prefix/integration/$service"
systemctl is-enabled --quiet "$service"
keep=yes
printf 'marble_viewfinder=installed|socket=enabled|prewarm=enabled\n'
