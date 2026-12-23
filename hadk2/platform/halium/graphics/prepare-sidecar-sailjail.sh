#!/bin/sh
# Expose the stock sandbox executors with their packaged execution modes.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
umask 077

fail() { printf 'marble_sailjail_setup=blocked|reason=%s\n' "$1" >&2; exit 1; }
boot=$(cat /proc/sys/kernel/random/boot_id)
read -r _ profile board < /marble-net/mainline-identity || fail boot-profile
[ "$profile:$board:$(uname -r)" = physical:marble:7.2.8 ] && [ -s /marble-net/sidecar-root ] || fail physical-sidecar-required
[ "$(readlink /proc/self/ns/mnt)" = "$(readlink /proc/1/ns/mnt)" ] || fail session-mount-namespace
case "$(findmnt -nr -o SOURCE,FSTYPE --mountpoint /)" in /dev/loop[0-9]*' ext4') ;; *) fail sidecar-required ;; esac
case ",$(findmnt -nr -o OPTIONS --mountpoint /)," in *,nosuid,*) ;; *) fail unexpected-root-flags ;; esac

state=/run/marble-sailjail-executors
firejail=/usr/bin/firejail
sailjail=/usr/bin/sailjail
case "${1:-start}" in
    stop)
        [ -f "$state/boot-id" ] || exit 0
        [ "$(cat "$state/boot-id")" = "$boot" ] || fail stale-executors
        for path in "$sailjail" "$firejail"; do
            if mountpoint -q "$path"; then
                [ "$(stat -Lc '%d:%i' "$path")" = "$(cat "$state/${path##*/}.identity")" ] || fail executable-mount-owner
                umount "$path"
            fi
        done
        rm -f "$state/boot-id" "$state/firejail.identity" "$state/sailjail.identity"
        rmdir "$state"
        exit 0
        ;;
    start) ;;
    *) fail usage-start-or-stop ;;
esac

verify_stock() {
    path=$1
    package=$2
    expected_mode=$3
    expected_owner=$4
    [ -f "$path" ] && [ ! -L "$path" ] && [ -x "$path" ] || fail executable-file
    [ "$(stat -c '%a:%U:%G' "$path")" = "$expected_mode:$expected_owner" ] || fail executable-mode
    hash=$(rpm -q --dump "$package" | awk -v path="$path" '$1 == path {print $4}')
    [ -n "$hash" ] && printf '%s  %s\n' "$hash" "$path" | sha256sum -c - || fail executable-package-digest
}
verify_stock "$firejail" firejail 4755 root:root
verify_stock "$sailjail" sailjail 2755 root:privileged
[ ! -e "$state" ] && ! mountpoint -q "$firejail" && ! mountpoint -q "$sailjail" || fail existing-mount
mkdir "$state"
vault=$(mktemp -d /run/marble-executables.XXXXXXXX)
complete=no
cleanup() {
    rc=$?
    trap - EXIT
    if [ "$complete" = no ]; then
        if mountpoint -q "$sailjail"; then umount "$sailjail" || rc=1; fi
        if mountpoint -q "$firejail"; then umount "$firejail" || rc=1; fi
        rm -f "$state/boot-id" "$state/firejail.identity" "$state/sailjail.identity"
        rmdir "$state" || rc=1
    fi
    if mountpoint -q "$vault"; then umount "$vault" || rc=1; fi
    rmdir "$vault" || rc=1
    exit "$rc"
}
trap cleanup EXIT
trap 'exit 1' INT HUP TERM
mount -t tmpfs -o size=2048k,mode=0700,suid,nodev tmpfs "$vault"
cp "$firejail" "$vault/firejail"
cp "$sailjail" "$vault/sailjail"
chown root:root "$vault/firejail"
chown root:privileged "$vault/sailjail"
chmod 4755 "$vault/firejail"
chmod 2755 "$vault/sailjail"
mount -o remount,ro,suid,nodev "$vault"
for path in "$firejail" "$sailjail"; do
    mount --bind "$vault/${path##*/}" "$path"
    opts=$(findmnt -nr -o OPTIONS --mountpoint "$path")
    case ",$opts," in *,nosuid,*|*,noexec,*) fail executable-mount-flags ;; esac
    case ",$opts," in *,ro,*nodev,*|*,nodev,*ro,*) ;; *) fail executable-mount-flags ;; esac
    stat -Lc '%d:%i' "$path" > "$state/${path##*/}.identity"
done
verify_stock "$firejail" firejail 4755 root:root
verify_stock "$sailjail" sailjail 2755 root:privileged
printf '%s\n' "$boot" > "$state/boot-id"
complete=yes
printf 'marble_sailjail_setup=ready|boot_id=%s|executors=stock-firejail-and-sailjail\n' "$boot"
