#!/bin/sh
# Diskless QEMU fixture's recorder for the production wrapper's readiness call.
set -eu
case "$1" in --pid=*) ;; *) exit 2 ;; esac
[ "${2:-}" = --ready ]
touch "$NOTIFY_SOCKET"
