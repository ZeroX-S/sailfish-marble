#!/bin/sh
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
pack=$(CDPATH='' cd -P "$(dirname "$0")" && pwd)
root=/
dry=no
fail() { echo "modem-gnss-v4: $*" >&2; exit 1; }
while [ "$#" -gt 0 ]; do
    case "$1" in
        --dry-run) dry=yes ;;
        --root) shift; [ "$#" -gt 0 ] || fail 'missing root directory'; root=$1 ;;
        *) fail 'usage: install-modem-gnss-v4.sh [--dry-run] [--root /mounted/root]' ;;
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
for manifest in V1-KMOD-SHA256SUMS V2-BASE-SHA256SUMS V3-BASE-SHA256SUMS; do
    (cd "$root" && sha256sum -c "$pack/$manifest" >/dev/null)
done

dir=usr/libexec/marble-modem
unit=usr/lib/systemd/system/marble-tftp-shadow.service
files="$dir/run-bounded $dir/tftp-observe.so $dir/diagnose-dms-online $dir/modem-control \
    $dir/run-tftp $dir/enter-tftp $unit"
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
    prior=$(awk -v p="$path" '$2 == p {print $1}' "$pack/V3-REPLACED-SHA256SUMS")
    if [ ! -e "$dst" ]; then
        [ -z "$prior" ] || fail "v3 file missing at $path"
    elif ! cmp -s "$src" "$dst"; then
        digest=$(sha256sum < "$dst")
        [ "${digest%% *}" = "$prior" ] || fail "unexpected file contents at $path"
    fi
done
if [ "$dry" = yes ]; then
    echo 'modem-gnss-v4 dry run passed'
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
    case "$path" in *.service|*.so|*/run-bounded) mode=0644 ;; *) mode=0755 ;; esac
    temp=$(mktemp "${dst%/*}/.marble-p3.XXXXXX")
    install -m "$mode" "$pack/payload/$path" "$temp"
    mv -f "$temp" "$dst"
    temp=
done
if [ "$root" = / ]; then systemctl daemon-reload; fi
echo 'modem-gnss-v4 staged. Activation is manual.'
