#!/bin/sh
# The RIL plugin resolves radio:radio via NSS before it drops privileges.
set -eu
[ "$(id -u)" = 0 ]
grep -Fxq ID=sailfishos /etc/sailfish-release
for db in passwd group; do
    record=$(getent "$db" 1001 || :)
    case "$record" in ''|radio:*) ;; *) echo "$db ID 1001 already allocated" >&2; exit 1;; esac
    record=$(getent "$db" radio || :)
    if [ -n "$record" ]; then
        idnum=$(printf '%s\n' "$record" | cut -d: -f3)
        [ "$idnum" = 1001 ] || { echo "$db radio has ID $idnum" >&2; exit 1; }
    fi
done
if ! getent group radio >/dev/null; then groupadd -r -g 1001 radio; fi
if ! getent passwd radio >/dev/null; then
    useradd -r -u 1001 -g radio -M -d /var/lib/ofono -s /sbin/nologin radio
fi
[ "$(id -u radio)" = 1001 ]
[ "$(id -g radio)" = 1001 ]
