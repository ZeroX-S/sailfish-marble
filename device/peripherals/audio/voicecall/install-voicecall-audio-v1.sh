#!/bin/sh
set -eu

fail() { printf '%s\n' "$*" >&2; exit 1; }

case ${1-} in
    --dry-run|--apply|--rollback) action=$1; shift ;;
    *) fail "Usage: $0 --dry-run|--apply|--rollback [--root DIRECTORY]" ;;
esac
root=/
if [ "$#" -ne 0 ]; then
    [ "$#" -eq 2 ] && [ "$1" = --root ] || fail "Expected --root DIRECTORY"
    root=$2
fi
root=$(CDPATH= cd -- "$root" && pwd -P) || fail "Invalid root directory"
root=${root%/}
bundle=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
state=$root/var/lib/marble-voicecall-audio-v1
owner=$state/installed
drop=etc/systemd/user/pulseaudio.service.d/96-marble-voicecall.conf
conf=etc/pulse/marble-voicecall.pa
bus=etc/dbus-1/system.d/96-marble-voicecall-dbus.conf
module=usr/lib64/pulse-17.0/modules/module-marble-voicecall.so

(cd "$bundle" && sha256sum -c SHA256SUMS) || fail "Bundle checksum failed"
grep -qx 'VERSION_ID=5.3.0.22' "$root/etc/sailfish-release" || fail "Expected Sailfish OS 5.3.0.22"
if [ "$action" != --rollback ]; then
    for required in etc/pulse/marble.pa usr/lib64/marble-audioreach/libpal.so \
                    usr/lib64/pulse-17.0/modules/module-meego-mainvolume.so; do
        [ -f "$root/$required" ] || fail "Missing P1 runtime file $required"
    done
fi

if [ "$action" != --dry-run ]; then
    [ "$(id -u)" -eq 0 ] || fail "This operation requires root"
    umask 022
    [ ! -L "$state" ] || fail "Invalid state directory $state"
    if [ "$action" = --rollback ] && [ ! -d "$state" ]; then
        printf '%s\n' 'Voice-call audio has no recorded installation.'
        exit 0
    fi
    mkdir -p "$state"
    mkdir "$state/lock" || fail "Voice-call installation is locked at $state/lock"
    tmp=
    cleanup() {
        if [ -n "$tmp" ]; then rm -f -- "$tmp"; fi
        rmdir "$state/lock"
    }
    trap cleanup 0
    trap 'exit 1' HUP INT TERM
fi

[ ! -L "$owner" ] || fail "Invalid installation marker $owner"
for path in "$module" "$bus" "$conf" "$drop"; do
    target=$root/$path
    if [ -e "$target" ] || [ -L "$target" ]; then
        [ -f "$owner" ] && [ ! -L "$target" ] && [ -f "$target" ] &&
            cmp -s "$bundle/payload/$path" "$target" || fail "Existing file differs or is unmanaged: $path"
    fi
    printf '%s %s\n' "$action" "/$path"
done

case $action in
    --apply)
        # Record ownership before touching the targets so interrupted apply is repeatable.
        : > "$owner"
        for path in "$module" "$bus" "$conf" "$drop"; do
            target=$root/$path
            if [ ! -f "$target" ]; then
                mkdir -p "$(dirname -- "$target")"
                staging=$target.marble-voicecall-new
                (set -C; : > "$staging") || fail "Stale staging file $staging"
                tmp=$staging
                cat "$bundle/payload/$path" > "$tmp"
                chmod 0644 "$tmp"
                mv -f -- "$tmp" "$target"
                tmp=
            fi
        done
        ;;
    --rollback)
        if [ -f "$owner" ]; then
            for path in "$drop" "$conf" "$bus" "$module"; do
                rm -f -- "$root/$path"
            done
            rm -f -- "$owner"
        fi
        ;;
esac

if [ "$action" != --dry-run ] && [ -z "$root" ]; then
    printf '%s\n' 'Changes take effect on the next user session or reboot.'
fi
