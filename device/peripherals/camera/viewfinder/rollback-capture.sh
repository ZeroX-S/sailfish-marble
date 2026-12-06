#!/bin/sh
set -eu
exec "$(dirname "$0")/install-capture.sh" --rollback
