#!/bin/sh
set -eu

test -f /marble-net/session-kept
test -s /marble-debug/authorized-key
server=/marble-debug/dropbearmulti
state=/run/marble-ssh
umask 077
mkdir -p "$state" /root/.ssh
chmod 0700 "$state" /root/.ssh
install -m 0600 /marble-debug/authorized-key /root/.ssh/authorized_keys
if [ ! -s "$state/host-key" ]; then
    "$server" dropbearkey -t ed25519 -f "$state/host-key"
fi
"$server" dropbearkey -y -f "$state/host-key" |
    grep '^ssh-ed25519 ' > "$state/host-key.pub"
install -m 0644 "$state/host-key.pub" /marble-net/www/ssh-host-key.pub
exec "$server" dropbear -F -E -s -g -j -k -p 192.168.231.1:2222 \
    -P "$state/dropbear.pid" -r "$state/host-key"
