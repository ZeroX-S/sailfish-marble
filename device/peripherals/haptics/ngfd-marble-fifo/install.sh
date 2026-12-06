#!/bin/sh
# File-level transaction for the packaged Stage 1A rootfs. Reboot separately.
set -eu
release=5.10.245-gki-g992742f9cdcc
bundle=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
[ "$#" -ge 1 ] && [ "$#" -le 2 ] || exit 2
case "$1" in
    apply) from=rollback to=payload ;;
    rollback) from=payload to=rollback ;;
    *) echo "usage: $0 {apply|rollback} [OFFLINE_ROOT]" >&2; exit 2 ;;
esac
root=$(readlink -f "${2:-/}")
[ -n "$root" ] && [ -d "$root" ] && [ "$(id -u)" -eq 0 ]
if [ "$root" = / ]; then
    [ "$(uname -r)" = "$release" ]
fi
grep -qx 'VERSION_ID=5.3.0.22' "$root/etc/sailfish-release"
[ -f "$root/lib/modules/$release/modules.builtin" ]
(cd "$bundle" && sha256sum -c SHA256SUMS)

# Serialize against another invocation on this root.
exec 9>"$root/run/marble-haptics-fix.lock"
flock -x 9
paths='lib/modules/'"$release"'/extra/marble/qcom-hv-haptics.ko
usr/lib64/marble-ngf/libngfd_ffmemless.so
usr/share/ngfd/events.d/90-marble-fifo-events.ini
usr/bin/marble-haptics-verify
etc/udev/rules.d/99-marble-haptics-fifo.rules
etc/profiled/90.marble-haptics.ini'

matches() {
    if [ -f "$1" ]; then
        [ -f "$2" ] && [ ! -L "$2" ] && cmp -s "$1" "$2"
    else
        [ ! -e "$2" ] && [ ! -L "$2" ]
    fi
}

place() {
    src=$bundle/$1/$2
    dest=$root/$2
    if [ -f "$src" ]; then
        case "$2" in usr/bin/*) mode=755 ;; *) mode=644 ;; esac
        temporary=$(mktemp "$dest.XXXXXXXX") || return
        if ! install -m "$mode" "$src" "$temporary" || ! mv -fT "$temporary" "$dest"; then
            rm -f -- "$temporary"
            return 1
        fi
    else
        rm -f -- "$dest"
    fi
}

all_from=yes
all_to=yes
for path in $paths; do
    matches "$bundle/$from/$path" "$root/$path" || all_from=no
    matches "$bundle/$to/$path" "$root/$path" || all_to=no
done
if [ "$all_to" = yes ]; then
    printf 'marble_haptics_install=%s|state=already-current\n' "$1"
    exit 0
fi
[ "$all_from" = yes ] || { echo "Stage 1A baseline or this bundle's exact installed files required" >&2; exit 1; }

changed=
restore() {
    code=$?
    trap - EXIT
    for path in $changed; do
        place "$from" "$path" || printf 'restore failed for %s\n' "$path" >&2
    done
    depmod -b "$root" "$release" || :
    exit "$code"
}
trap restore EXIT
trap 'exit 1' HUP INT TERM

for path in $paths; do
    changed="$path $changed"
    place "$to" "$path"
    matches "$bundle/$to/$path" "$root/$path"
done
depmod -b "$root" "$release"
trap - EXIT HUP INT TERM
printf 'marble_haptics_install=%s|state=verified\n' "$1"
