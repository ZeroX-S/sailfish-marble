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
root=$(CDPATH='' cd -- "$root" && pwd -P) || fail "Invalid root directory"
root=${root%/}
bundle=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd -P)
state=$root/var/lib/marble-audio-wired-v1

(cd "$bundle" && sha256sum -c SHA256SUMS)
grep -qx 'VERSION_ID=5.3.0.22' "$root/etc/sailfish-release" || fail "Expected Sailfish OS 5.3.0.22"
if [ "$action" != --rollback ]; then
    for path in usr/lib64/marble-audioreach/libpal.so usr/lib64/pulse-17.0/modules/module-meego-mainvolume.so; do
        [ -f "$root/$path" ] || fail "Missing Marble runtime file /$path"
    done
fi

if [ "$action" != --dry-run ]; then
    [ "$(id -u)" -eq 0 ] || fail "This operation requires root"
    umask 077
    [ ! -L "$state" ] || fail "Invalid state directory $state"
    mkdir -p "$state"
    exec 9>"$state/lock"
    flock -x 9
fi

replace() {
    dest=$2
    (umask 022; mkdir -p "$(dirname -- "$dest")")
    staging=$(mktemp -d "${dest}.wired.XXXXXXXX")
    if [ "${3-}" = payload ]; then
        install -m 0644 -o 0 -g 0 -- "$1" "$staging/file"
    else
        cp -a -- "$1" "$staging/file"
    fi
    mv -fT -- "$staging/file" "$dest"
    rmdir "$staging"
    staging=
}

rollback() {
    while IFS= read -r path; do
        if [ -e "$state/original/$path" ] || [ -L "$state/original/$path" ]; then
            replace "$state/original/$path" "$root/$path"
        else
            rm -f -- "$root/$path"
        fi
    done < "$state/original/files"
    rm -rf -- "$state/original"
}

# Validate every destination before backing up or replacing anything.
while IFS= read -r path; do
    target=$root/$path
    if [ -e "$target" ] && [ ! -f "$target" ] && [ ! -L "$target" ]; then
        fail "Target is not a regular file or symlink: /$path"
    fi
    printf '%s /%s\n' "$action" "$path"
done < "$bundle/FILES"

case "$action" in
    --apply)
        if [ ! -d "$state/original" ]; then
            pending=$(mktemp -d "$state/backup.XXXXXXXX")
            trap 'rm -rf -- "$pending"' 0
            trap 'exit 1' HUP INT TERM
            cp "$bundle/FILES" "$pending/files"
            while IFS= read -r path; do
                if [ -e "$root/$path" ] || [ -L "$root/$path" ]; then
                    mkdir -p "$pending/$(dirname -- "$path")"
                    cp -a -- "$root/$path" "$pending/$path"
                fi
            done < "$bundle/FILES"
            mv -T "$pending" "$state/original"
            trap - 0 HUP INT TERM
        fi
        cmp -s "$bundle/FILES" "$state/original/files" || fail "Installed manifest differs. Roll back first."
        staging=
        trap 'status=$?; trap - 0; [ -z "$staging" ] || rm -rf -- "$staging"; if [ "$status" -ne 0 ]; then rollback; fi; exit "$status"' 0
        trap 'exit 1' HUP INT TERM
        while IFS= read -r path; do
            replace "$bundle/payload/$path" "$root/$path" payload
        done < "$bundle/FILES"
        ;;
    --rollback)
        if [ -d "$state/original" ]; then
            rollback
        fi
        ;;
esac

if [ "$action" != --dry-run ] && [ -z "$root" ]; then
    printf '%s\n' 'Reboot to apply the PulseAudio configuration and the jack udev rule together.'
fi
