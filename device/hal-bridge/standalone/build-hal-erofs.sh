#!/bin/sh
set -eu
here=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
exec unshare --mount --propagation private python3 "$here/build-hal-erofs.py" "$@"
