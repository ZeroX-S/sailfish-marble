#!/bin/sh
set -eu
[ "$#" -eq 0 ] || exit 2
dir=$(CDPATH= cd "$(dirname "$0")" && pwd)
exec "$dir/install-viewfinder.sh" --rollback
