#!/bin/sh
set -eu
[ "$#" -le 2 ] || exit 2
case "${1:---dry-run}" in
    --dry-run|--apply) ;;
    *) echo "usage: $0 --dry-run|--apply [all|power|radio|ir]" >&2; exit 2 ;;
esac
bundle=$(CDPATH='' cd -P "$(dirname "$0")" && pwd)
exec sh "$bundle/polish-transaction.sh" "${1:---dry-run}" "${2:-all}"
