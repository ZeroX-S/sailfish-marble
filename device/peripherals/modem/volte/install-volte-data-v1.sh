#!/bin/sh
# Invoke explicitly. The trial unit has no install target or automatic start.
set -eu
umask 022

die() {
    printf '%s\n' "$*" >&2
    exit 1
}

case "${1:-}" in
    --dry-run|--apply|--rollback) action=$1; shift ;;
    *) die "Usage: $0 --dry-run|--apply|--rollback [--root DIR]" ;;
esac
root=
if [ "$#" -ne 0 ]; then
    [ "$#" -eq 2 ] && [ "$1" = --root ] || die 'Expected --root DIR'
    root=$(CDPATH='' cd -P "$2" && pwd) || die 'Invalid root'
    [ "$root" != / ] || root=
fi
bundle=$(CDPATH='' cd -P "$(dirname "$0")" && pwd)
(cd "$bundle"; sha256sum -c SHA256SUMS)

# Paths are fixed so a bundle cannot redirect install or rollback operations.
plan() {
    cat <<'EOF'
0755 /usr/lib64/ofono/plugins/binder-ext-qti.so
0755 /usr/libexec/marble-volte-v1/enter-ims
0755 /usr/libexec/marble-volte-v1/run-ims-trial
0755 /usr/libexec/marble-volte-v1/start-trial
0755 /usr/libexec/marble-volte-v1/radio-properties-ims
0644 /usr/share/marble-volte-v1/hidl-services
0644 /etc/systemd/system/marble-volte-trial.service
0644 /etc/systemd/system/marble-radio-hal.service.d/99-marble-volte-v1.conf
0644 /etc/systemd/system/marble-radio-properties.service.d/99-marble-volte-v1.conf
0644 /etc/systemd/system/ofono.service.d/99-marble-volte-v1.conf
0644 /etc/ofono/binder.d/99-marble-volte-v1.conf
EOF
}

if [ "$action" = --dry-run ]; then
    printf 'Opt-in installation targets under %s\n' "${root:-/}"
    plan
    exit 0
fi

[ "$(id -u)" = 0 ] || die 'Apply and rollback require root'
grep -Eq '^ID="?sailfishos"?$' "$root/etc/sailfish-release" || die 'Expected a Sailfish root'
if [ -z "$root" ] && [ "$action" = --apply ]; then
    [ "$(uname -m)" = aarch64 ] || die 'Expected AArch64'
    for package in ofono-binder-plugin libofonobinderpluginext; do
        [ "$(rpm -q --qf '%{VERSION}' "$package")" = 1.1.41 ] ||
            die "Expected $package 1.1.41"
    done
    [ "$(rpm -q --qf '%{VERSION}' libgbinder-radio)" = 1.6.7 ] ||
        die 'Expected libgbinder-radio 1.6.7'
    [ -x /usr/libexec/marble-modem/run-hal ] || die 'Missing marble-radio-hal runtime'
    prefix_lines=$(wc -l < "$bundle/hidl-services.base")
    if ! head -n "$prefix_lines" "$bundle/payload/usr/share/marble-volte-v1/hidl-services" |
            cmp -s - /usr/libexec/marble-modem/hidl-services; then
        die 'Installed HIDL declarations differ from the baseline for this overlay'
    fi
fi

lock=$root/run/marble-volte-v1.install
mkdir -m 0700 "$lock" || die 'A VoLTE install transaction is already running'
committed=yes
cleanup() {
    if [ "$committed" = no ]; then
        plan | while read -r mode path; do
            rm -f "$root$path.volte-v1-new"
            if [ -f "$root$path" ] && cmp -s "$bundle/payload$path" "$root$path"; then
                rm -f "$root$path"
            fi
        done
        if [ -z "$root" ]; then systemctl daemon-reload || :; fi
    fi
    rmdir "$lock"
}
trap cleanup 0
trap 'exit 1' HUP INT TERM

plan | while read -r mode path; do
    target=$root$path
    parent=${target%/*}
    while [ "$parent" != "$root" ] && [ -n "$parent" ]; do
        [ ! -L "$parent" ] || die "Refusing symlink directory $parent"
        parent=${parent%/*}
    done
    [ ! -L "$target" ] && [ ! -L "$target.volte-v1-new" ] ||
        die "Refusing symlink at $target"
    if [ "$action" = --apply ]; then
        [ ! -e "$target" ] && [ ! -e "$target.volte-v1-new" ] ||
            die "Existing file at $target"
    elif [ -e "$target" ]; then
        [ -f "$target" ] && cmp -s "$bundle/payload$path" "$target" ||
            die "Installed file differs at $target"
    fi
done

if [ "$action" = --apply ]; then
    committed=no
    plan | while read -r mode path; do
        target=$root$path
        mkdir -p "${target%/*}"
        install -m "$mode" "$bundle/payload$path" "$target.volte-v1-new"
        mv "$target.volte-v1-new" "$target"
    done
    if [ -z "$root" ]; then systemctl daemon-reload; fi
    committed=yes
    printf 'VoLTE candidate installed. Start marble-volte-trial explicitly.\n'
else
    if [ -z "$root" ] && systemctl is-active --quiet marble-volte-trial.service; then
        systemctl stop marble-volte-trial.service
    fi
    plan | while read -r mode path; do rm -f "$root$path"; done
    if [ -z "$root" ]; then systemctl daemon-reload; fi
    printf 'VoLTE candidate files removed.\n'
fi
