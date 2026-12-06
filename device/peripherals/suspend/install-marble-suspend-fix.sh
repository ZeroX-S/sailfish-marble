#!/bin/sh
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
umask 077

bundle=$(CDPATH='' cd "$(dirname "$0")" && pwd)
backup=/var/lib/marble-suspend-fix-v1
unit=marble-suspend-config.service
release=5.10.245-gki-g992742f9cdcc
ini=/lib/firmware/qca6490/WCNSS_qcom_cfg.ini
primary=/lib/firmware/wlan/qca_cld/qca_cld3_qca6490/WCNSS_qcom_cfg.ini
execdir=/usr/libexec/marble-suspend
unitfile=/usr/lib/systemd/system/$unit
[ "$(id -u)" = 0 ]
[ "$(uname -r)" = "$release" ]
grep -Fxq ID=sailfishos /etc/sailfish-release
grep -Fxq VERSION_ID=5.3.0.22 /etc/sailfish-release

case "${1:-}" in dry-run|install|rollback) action=$1 ;; *) echo "Usage: $0 dry-run|install|rollback" >&2; exit 2 ;; esac
if [ "$action" != rollback ]; then
    (cd "$bundle" && sha256sum -c SHA256SUMS >/dev/null)
fi
exec 8>/run/lock/marble-suspend-install.lock
flock -n -x 8

# Atomically replace individual files. A completed snapshot allows recovery
# after a partial install or a failed service start.
replace()
{
    from=$1 to=$2
    [ -d "${to%/*}" ]
    temp=$(mktemp "${to%/*}/.marble-suspend.XXXXXX") || return 1
    if ! cp -p "$from" "$temp" || ! mv -fT "$temp" "$to"; then
        rm -f "$temp"
        return 1
    fi
}

payload_check()
{
    # Accept the audited release file or its exact OTA ancestor. Other layouts
    # may contain local WLAN fixes and require an explicit merge.
    for file in "$ini" "$primary"; do
        [ -f "$file" ] && [ ! -L "$file" ] || return 1
        sum=$(sha256sum "$file") || return 1
        case "${sum%% *}" in
            96456cb045ff93a205c6f87a12be029cda5b4e0a893884a58f7e720f50043269|82f0709c58fa061260e909cbced61ddc4cc6eae4eea8d7896a2decce938f19cf) ;;
            *) echo "Unrecognized WLAN INI: $file" >&2; return 1 ;;
        esac
    done
    [ -d "${unitfile%/*}" ]
}

files()
{
    printf '%s\n' "$ini" "$primary" "$execdir/configure" \
        "$execdir/probe-marble-suspend-v2.sh" "$execdir/boottime-minus-monotonic" "$unitfile"
}

guard_existing()
{
    # A pre-existing unit, drop-in or package installation has its own owner.
    [ ! -e "$execdir" ] && [ ! -L "$execdir" ]
    [ ! -e "$unitfile" ] && [ ! -L "$unitfile" ]
    [ "$(systemctl show -p LoadState "$unit")" = LoadState=not-found ]
    [ ! -e "/etc/systemd/system/$unit.d" ] && [ ! -e "/run/systemd/system/$unit.d" ]
}

snapshot()
{
    pending=$(mktemp -d /var/lib/.marble-suspend-fix.XXXXXX)
    if ! (cd / && cp -p --parents ".${ini}" ".${primary}" "$pending"); then
        rm -rf "$pending"
        return 1
    fi
    if ! mv -T "$pending" "$backup"; then
        rm -rf "$pending"
        return 1
    fi
}

restore_files()
{
    if [ ! -d "$backup" ]; then return 0; fi
    if [ -f "$unitfile" ]; then
        systemctl stop "$unit" || return 1
        # Retry a previous failed ExecStop if systemd already marked it failed.
        "$execdir/configure" restore || return 1
        if [ -d /run/marble-suspend-config ]; then rmdir /run/marble-suspend-config || return 1; fi
        systemctl disable "$unit" || return 1
    fi
    for file in "$ini" "$primary"; do
        replace "$backup$file" "$file" || return 1
    done
    rm -f "$unitfile" "$execdir/configure" "$execdir/probe-marble-suspend-v2.sh" \
        "$execdir/boottime-minus-monotonic" || return 1
    if [ -d "$execdir" ]; then rmdir "$execdir" || return 1; fi
    systemctl daemon-reload || return 1
    rm -rf "$backup"
}

restore_failed_install()
{
    if [ "$1" -ne 0 ]; then restore_files || echo "Install rollback needs attention" >&2; fi
}

case "$action" in
    dry-run)
        payload_check
        if [ ! -d "$backup" ]; then guard_existing; fi
        ;;
    install)
        payload_check
        if [ ! -d "$backup" ]; then
            guard_existing
            snapshot
        fi
        trap 'restore_failed_install "$?"' EXIT
        trap 'exit 1' HUP INT TERM
        install -d -m 0755 "$execdir"
        for file in $(files); do
            # Skip identical firmware copies to preserve the production inode.
            if [ -f "$file" ] && cmp -s "$bundle/payload$file" "$file"; then continue; fi
            replace "$bundle/payload$file" "$file"
        done
        systemctl daemon-reload
        systemctl enable "$unit"
        systemctl start "$unit"
        ;;
    rollback) restore_files ;;
esac
printf 'marble_suspend_bundle=%s ok\n' "$action"
