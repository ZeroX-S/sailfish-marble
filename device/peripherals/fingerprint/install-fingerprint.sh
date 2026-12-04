#!/bin/sh
set -eu
usage() { echo 'usage: install-fingerprint.sh [--dry-run] [--root /target]' >&2; exit 2; }
root=/
dry=no
while [ "$#" -gt 0 ]; do
    case $1 in
        --dry-run) dry=yes; shift ;;
        --root) [ "$#" -ge 2 ] || usage; root=$2; shift 2 ;;
        *) usage ;;
    esac
done
case $root in /*) ;; *) usage ;; esac
pack=$(CDPATH='' cd -P "$(dirname "$0")" && pwd)
root=$(CDPATH='' cd -P "$root" && pwd)
cd "$pack"
sha256sum -c SHA256SUMS >/dev/null
# Only verified regular files may be installed. No package transaction or activation occurs here.
(cd "$root" && sha256sum -c "$pack/BASE-SHA256SUMS" >/dev/null)
if [ "$dry" = yes ]; then
    echo "Dry-run: payload and pinned 226 modules verified. Kernel release disposition: $(cat KERNEL-GATE)."
    exit 0
fi
if [ "$(cat KERNEL-GATE)" != PASS ]; then
    echo 'Fingerprint installation held by the full-tree kernel gate. See evidence/kernel-gate.txt.' >&2
    exit 1
fi
test "$(id -u)" = 0
rel=5.10.245-gki-g992742f9cdcc
if [ "$root" = / ]; then
    test "$(uname -r)" = "$rel"
    if systemctl is-active --quiet marble-fp-hal.service; then echo 'Stop the fingerprint trial before installation.' >&2; exit 1; fi
fi
tmp=
trap '[ -z "$tmp" ] || rm -f "$tmp"' 0
while read -r digest path; do
    case $path in payload/*) ;; *) continue ;; esac
    target=$root/${path#payload/}
    mkdir -p "${target%/*}"
    tmp=$(mktemp "${target%/*}/.fingerprint.XXXXXX")
    cp "$path" "$tmp"
    if [ -x "$path" ]; then chmod 0755 "$tmp"; else chmod 0644 "$tmp"; fi
    mv -f "$tmp" "$target"
    tmp=
done < SHA256SUMS
depmod -b "$root" "$rel"
if [ "$root" = / ]; then systemctl daemon-reload; udevadm control --reload-rules; fi
echo 'Fingerprint diagnostics staged for manual activation.'
