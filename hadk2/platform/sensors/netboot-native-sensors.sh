#!/bin/sh
set -eu

case "$#" in 0|3) ;; *) exit 2;; esac
storage=${1:-/usr/local/libexec/marble-native-hal-storage}
slpi=${2:-/marble-native-slpi/probe-native-slpi.sh}
ssc=${3:-/marble-native-ssc/probe-native-ssc.sh}
test -n "${NOTIFY_SOCKET:-}"
test -f /marble-net/session-kept
grep -Fxq ID=sailfishos /etc/sailfish-release
IFS= read -r boot_id < /proc/sys/kernel/random/boot_id

worker=
stop_service()
{
    if [ -n "$worker" ]; then wait "$worker" || :; fi
    test ! -d /run/marble-slpi-probe.lock
    exit 0
}
trap stop_service TERM
export MARBLE_SSC_PERSIST_REGISTRY=1
/bin/sh "$storage" --system-ext -- "$slpi" "$boot_id" -- "$ssc" serve &
worker=$!
wait "$worker"
