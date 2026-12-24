# Wave 19B: limit the migration to the running system's root.
wave19b_migrate()
(
    export LC_ALL=C
    [ -d /run/systemd/system ] || exit 0
    live_root=$(stat -Lc '%d:%i' /proc/1/root) || exit 0
    [ "$(stat -c '%d:%i' /)" = "$live_root" ] || exit 0
    device=${live_root%:*}
    same_path()
    {
        [ ! -L "$1" ] && [ "$(readlink -f "$1")" = "$1" ] &&
            [ "$(stat -c '%d' "$1")" = "$device" ]
    }
    for p in / /usr /usr/lib /usr/lib/systemd /usr/lib/systemd/system /usr/libexec /usr/share /usr/share/licenses; do
        if [ -d "$p" ] && same_path "$p" && [ "$(stat -c '%u:%g' "$p")" = 501:20 ]; then
            chmod 0755 "$p" && chown 0:0 "$p" || exit 1
        fi
    done
    rpm -q filesystem >/dev/null || exit 1
    for p in /etc/mce/._91-marble-dt2w.conf /etc/mce/._91-marble-dt2w.ini /etc/modprobe.d/._90-marble-ir-quarantine.conf; do
        [ -f "$p" ] && same_path "$p" || continue
        magic=$(od -An -tx1 -N4 "$p") || exit 1
        [ "$(printf '%s' "$magic" | tr -d '[:space:]')" = 00051607 ] || continue
        if owner=$(rpm -qf "$p" 2>&1); then
            continue
        fi
        [ "$owner" = "file $p is not owned by any package" ] || exit 1
        rm -f -- "$p" || exit 1
    done
)
wave19b_migrate || echo 'Wave 19B rootfs hygiene migration needs review' >&2
