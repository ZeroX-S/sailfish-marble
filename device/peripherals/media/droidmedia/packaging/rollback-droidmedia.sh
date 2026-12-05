#!/bin/sh
set -eu
pack=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)
exec /bin/sh "$pack/install-droidmedia.sh" --rollback
