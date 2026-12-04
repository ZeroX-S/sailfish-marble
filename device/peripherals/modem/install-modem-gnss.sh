#!/bin/sh
set -eu
pack=$(CDPATH='' cd -P "$(dirname "$0")" && pwd)
root=/
dry=no
while [ "$#" -gt 0 ]; do
    case "$1" in
        --dry-run) dry=yes ;;
        --root) shift; [ "$#" -gt 0 ] || exit 2; root=$1 ;;
        *) echo 'usage: install-modem-gnss.sh [--dry-run] [--root /mounted/root]' >&2; exit 2 ;;
    esac
    shift
done
root=$(CDPATH='' cd -P "$root" && pwd)
rel=5.10.245-gki-g992742f9cdcc
fail() { echo "modem pack: $*" >&2; exit 1; }
(cd "$pack" && sha256sum -c SHA256SUMS >/dev/null)
grep -Fxq ID=sailfishos "$root/etc/sailfish-release"
grep -Eq '^VERSION_ID="?5\.3\.0\.22"?$' "$root/etc/sailfish-release"
[ "$root" != / ] || [ "$(uname -r)" = "$rel" ]
(cd "$root" && sha256sum -c "$pack/BASE-SHA256SUMS" >/dev/null)
# Only install manifest-listed regular files. Refuse a redirect outside an
# inactive root, or an unrelated pre-existing configuration/module.
destcheck() {
    d=${1%/*}
    while [ ! -d "$d" ]; do
        [ ! -L "$d" ] || fail "$d is a broken link"
        d=${d%/*}
        [ -n "$d" ] || d=/
    done
    p=$(CDPATH='' cd -P "$d" && pwd)
    case "$p/" in "${root%/}/"*) ;; *) fail "directory escapes target root";; esac
    [ ! -L "$1" ] || fail "$1 is a link"
}
visit() {
    phase=$1
    while read -r digest file; do
        case "$file" in payload/*) ;; *) continue ;; esac
        relfile=${file#payload/}
        dst=${root%/}/$relfile
        src=$pack/$file
        destcheck "$dst"
        if [ -e "$dst" ]; then
            [ -f "$dst" ] && cmp -s "$src" "$dst" || fail "conflicting $relfile"
        elif [ "$phase" = install ]; then
            mkdir -p "${dst%/*}"
            mode=0644
            if [ -x "$src" ]; then mode=0755; fi
            temp=$(mktemp "${dst%/*}/.marble-p3.XXXXXX")
            install -m "$mode" "$src" "$temp"
            mv -f "$temp" "$dst"
        fi
    done < "$pack/SHA256SUMS"
}
visit check
if [ "$dry" = yes ]; then echo 'stage-only dry run passed'; exit 0; fi
[ "$(id -u)" = 0 ]
command -v depmod >/dev/null
# Manifest order puts the autoload blacklist ahead of all module files.
visit install
depmod -b "$root" "$rel"
if [ "$root" = / ]; then systemctl daemon-reload; fi
echo 'Modem pack staged. Activation is manual.'
