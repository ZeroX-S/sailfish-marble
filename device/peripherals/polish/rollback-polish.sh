#!/bin/sh
set -eu
[ "$#" -le 1 ] || exit 2
case "${1:---dry-run}" in
    --dry-run) action=--rollback-dry-run ;;
    --apply) action=--rollback ;;
    *) echo "usage: $0 --dry-run|--apply" >&2; exit 2 ;;
esac
bundle=$(CDPATH='' cd -P "$(dirname "$0")" && pwd)
exec sh "$bundle/polish-transaction.sh" "$action" all
