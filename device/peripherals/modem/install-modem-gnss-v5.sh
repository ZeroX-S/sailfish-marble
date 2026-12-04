#!/bin/sh
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
pack=$(CDPATH='' cd -P "$(dirname "$0")" && pwd)
root=/
dry=no
fail() { echo "modem-gnss-v5: $*" >&2; exit 1; }
while [ "$#" -gt 0 ]; do
    case "$1" in
        --dry-run) dry=yes ;;
        --root) shift; [ "$#" -gt 0 ] || fail 'missing root directory'; root=$1 ;;
        *) fail 'usage: install-modem-gnss-v5.sh [--dry-run] [--root /mounted/root]' ;;
    esac
    shift
done
root=$(CDPATH='' cd -P "$root" && pwd)
prefix=${root%/}
(cd "$pack" && sha256sum -c SHA256SUMS >/dev/null)
grep -Fxq ID=sailfishos "$prefix/etc/sailfish-release"
grep -Eq '^VERSION_ID="?5\.3\.0\.22"?$' "$prefix/etc/sailfish-release"
[ "$root" != / ] || [ "$(uname -r)" = 5.10.245-gki-g992742f9cdcc ] || fail 'unexpected running kernel'
(cd "$root" && sha256sum -c "$pack/V4-BASE-SHA256SUMS" >/dev/null)

d=usr/libexec/marble-modem
u=usr/lib/systemd/system
files="$d/diagnose-dms-online $d/enter-tee $d/enter-tftp $d/modem-control $d/modem-slot $d/run-hal $d/run-tee \
    $d/run-tftp $d/tftp-observe.so $d/wait-tee $u/marble-modem-prepare.service \
    $u/marble-modem-tee.service $u/marble-mss.service $u/marble-tftp-shadow.service"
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
    prior=$(awk -v p="$path" '$2 == p {print $1}' "$pack/V4-REPLACED-SHA256SUMS")
    if [ ! -e "$dst" ]; then
        [ -z "$prior" ] || fail "v4 file missing at $path"
    elif ! cmp -s "$src" "$dst"; then
        digest=$(sha256sum < "$dst")
        [ "${digest%% *}" = "$prior" ] || fail "unexpected file contents at $path"
    fi
done
if [ "$dry" = yes ]; then
    echo 'modem-gnss-v5 dry run passed'
    exit 0
fi

[ "$(id -u)" = 0 ] || fail 'root is required for installation'
if [ "$root" = / ]; then
    for unit in marble-mss marble-tftp-shadow marble-rmtfs-shadow marble-modem-prepare \
        marble-modem-tee marble-radio-hal marble-radio-properties marble-radio-state; do
        if systemctl is-active --quiet "$unit.service"; then fail "stop $unit.service before updating"; fi
    done
fi

temp=
trap '[ -z "$temp" ] || rm -f "$temp"' 0
trap 'exit 1' HUP INT TERM
for path in $files; do
    dst=$prefix/$path
    case "$path" in *.service|*.so|*/modem-slot) mode=0644 ;; *) mode=0755 ;; esac
    temp=$(mktemp "${dst%/*}/.marble-p3.XXXXXX")
    install -m "$mode" "$pack/payload/$path" "$temp"
    mv -f "$temp" "$dst"
    temp=
done
if [ "$root" = / ]; then systemctl daemon-reload; fi
echo 'modem-gnss-v5 staged. Activation is manual.'
