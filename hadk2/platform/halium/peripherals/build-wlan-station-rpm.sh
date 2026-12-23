#!/bin/bash
# The current station package is the full Android HIDL/D-Bus control path.
set -euo pipefail
here=$(cd -- "$(dirname -- "$0")" && pwd -P)
exec bash "$here/build-wifi-control-rpm.sh" "$@"
