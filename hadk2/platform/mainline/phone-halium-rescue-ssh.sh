#!/bin/sh
# Keep the authenticated recovery shell independent of userland account lookups.
set -eu

bb=/marble-net/.watchdog/busybox
state=/run/marble-rescue-ssh
accounts=/marble-debug/rescue-accounts
server=/marble-debug/dropbearmulti

case "${1:-}" in
    prepare)
        [ "$("$bb" id -u)" = 0 ] && [ -s /marble-net/mainline-identity ]
        "$bb" mkdir -m 0700 "$accounts"
        "$bb" awk -F: -v home="$state/home" -v shell="$state/bin/sh" '
            BEGIN {OFS=":"}
            $1 == "root" && $3 == 0 && $4 == 0 {
                $6=home
                $7=shell
                print
                found++
            }
            END {if (found != 1) exit 1}
        ' /etc/passwd > "$accounts/passwd"
        "$bb" awk -F: '$1 == "root" {print; found++} END {if (found != 1) exit 1}' \
            /etc/shadow > "$accounts/shadow"
        printf '%s\n' 'root:x:0:' > "$accounts/group"
        printf '%s\n' 'passwd: files' 'group: files' 'shadow: files' > "$accounts/nsswitch.conf"
        printf '%s\n' "$state/bin/sh" > "$accounts/shells"
        "$bb" chmod 0600 "$accounts/passwd" "$accounts/shadow" "$accounts/group" \
            "$accounts/nsswitch.conf" "$accounts/shells"
        ;;
    start)
        [ -f /marble-net/session-kept ] && [ -s "$accounts/passwd" ] && [ -s "$accounts/shadow" ]
        [ -s /run/marble-ssh/host-key ] && [ -s /marble-debug/authorized-key ]
        "$bb" mkdir -m 0700 "$state"
        "$bb" mkdir -m 0700 "$state/home" "$state/keys"
        "$bb" mkdir -m 0755 "$state/bin"
        "$bb" ln -s "$bb" "$state/bin/sh"
        "$bb" cp /marble-debug/authorized-key "$state/keys/authorized_keys"
        "$bb" chmod 0600 "$state/keys/authorized_keys"
        exec /usr/bin/unshare --mount --propagation private "$bb" sh "$0" inside
        ;;
    inside)
        [ "$("$bb" id -u)" = 0 ] && [ -s "$state/keys/authorized_keys" ]
        for name in passwd shadow group nsswitch.conf shells; do
            "$bb" mount --bind "$accounts/$name" "/etc/$name"
        done
        if [ -d /run/nscd ]; then
            "$bb" mount -t tmpfs -o mode=0755,nodev,nosuid,noexec tmpfs /run/nscd
        fi
        exec "$server" dropbear -F -E -s -g -j -k -m -G root \
            -D "$state/keys" -c /marble-debug/rescue-command \
            -p 192.168.231.1:2223 -P "$state/dropbear.pid" -r /run/marble-ssh/host-key
        ;;
    *) exit 2 ;;
esac
