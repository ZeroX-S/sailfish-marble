#!/bin/sh
set -eu
pack=$(CDPATH='' cd -P "$(dirname "$0")" && pwd)
root=/
dry=no
fail() { echo "modem-gnss-v3: $*" >&2; exit 1; }
while [ "$#" -gt 0 ]; do
    case "$1" in
        --dry-run) dry=yes ;;
        --root) shift; [ "$#" -gt 0 ] || fail 'missing root directory'; root=$1 ;;
        *) fail 'usage: install-modem-gnss-v3.sh [--dry-run] [--root /mounted/root]' ;;
    esac
    shift
done
root=$(CDPATH='' cd -P "$root" && pwd)
prefix=${root%/}
release=5.10.245-gki-g992742f9cdcc
(cd "$pack" && sha256sum -c SHA256SUMS >/dev/null)
grep -Fxq ID=sailfishos "$prefix/etc/sailfish-release"
grep -Eq '^VERSION_ID="?5\.3\.0\.22"?$' "$prefix/etc/sailfish-release"
[ "$root" != / ] || [ "$(uname -r)" = "$release" ] || fail 'unexpected running kernel'
(cd "$root" && sha256sum -c "$pack/V2-BASE-SHA256SUMS" >/dev/null)
(cd "$root" && sha256sum -c "$pack/V1-KMOD-SHA256SUMS" >/dev/null)

dir=usr/libexec/marble-modem
units=usr/lib/systemd/system
files="$dir/seed-modem-rfs $dir/enter-tftp $dir/run-tftp $dir/dms-offline-reason \
$dir/diagnose-dms-online $dir/radio-properties $dir/hal-state $dir/efs-shadow \
$dir/run-shadow $dir/enter-shadow usr/lib/marble-modem/jail/bin/rmtfs \
$dir/modem-control $units/marble-tftp-shadow.service $units/marble-mss.service"
for path in $files; do
    src=$pack/payload/$path
    dst=$prefix/$path
    [ -f "$src" ] && [ ! -L "$src" ] || fail "missing regular payload file $path"
    grep -Eq "^[[:xdigit:]]{64}  payload/$path\$" "$pack/SHA256SUMS" ||
        fail "missing checksum for $path"
    parent=$(CDPATH='' cd -P "${dst%/*}" && pwd)
    case "$parent/" in "$prefix/"*) ;; *) fail 'directory escapes target root' ;; esac
    [ ! -L "$dst" ] || fail "$path is a symbolic link"
    [ ! -e "$dst" ] || [ -f "$dst" ] || fail "$path is not a regular file"
done
if [ "$dry" = yes ]; then
    echo 'modem-gnss-v3 dry run passed'
    exit 0
fi

[ "$(id -u)" = 0 ] || fail 'root is required for installation'
if [ "$root" = / ]; then
    for unit in marble-mss marble-tftp-shadow marble-rmtfs-shadow marble-modem-prepare \
        marble-radio-hal marble-radio-properties marble-radio-state; do
        if systemctl is-active --quiet "$unit.service"; then fail "stop $unit.service before updating"; fi
    done
fi

temp=
trap '[ -z "$temp" ] || rm -f "$temp"' 0
trap 'exit 1' HUP INT TERM
for path in $files; do
    dst=$prefix/$path
    case "$path" in *.service) mode=0644 ;; *) mode=0755 ;; esac
    temp=$(mktemp "${dst%/*}/.marble-p3.XXXXXX")
    install -m "$mode" "$pack/payload/$path" "$temp"
    mv -f "$temp" "$dst"
    temp=
done
if [ "$root" = / ]; then systemctl daemon-reload; fi
echo 'modem-gnss-v3 staged. Activation is manual.'
