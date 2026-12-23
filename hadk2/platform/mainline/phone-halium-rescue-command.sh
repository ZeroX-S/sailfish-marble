#!/run/marble-rescue-ssh/bin/sh
set -eu
bb=/marble-net/.watchdog/busybox
command=${SSH_ORIGINAL_COMMAND:-'printf "Marble recovery shell\n"; exec /marble-net/.watchdog/busybox sh'}
exec "$bb" nsenter -t 1 -m -- "$bb" sh -c "$command"
