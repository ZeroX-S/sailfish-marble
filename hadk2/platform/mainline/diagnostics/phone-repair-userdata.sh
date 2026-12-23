#!/bin/sh
# Own the offline repair and its return lease independently of the SSH session.
set -eu
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
umask 077

fail()
{
    printf 'marble_userdata_repair=blocked|reason=%s\n' "$1" >&2
    exit 1
}

[ "$#" = 5 ] || fail stage-run-boot-size-and-sha-required
stage=$1
run=$2
boot=$3
bytes=$4
sha=$5
case "$stage" in /run/marble-userdata-repair.*) ;; *) fail stage ;; esac
[ "$(findmnt -nr -o FSTYPE --target "$stage")" = tmpfs ] && [ "$(readlink -f "$stage")" = "$stage" ] || fail stage
exec >"$stage/repair.log" 2>&1

[ "$(id -u):$(uname -r)" = 0:7.2.8 ] && [ "$(cat /proc/sys/kernel/random/boot_id)" = "$boot" ] || fail boot-identity
[ "$(cat /marble-net/mainline-identity)" = "$run physical marble" ] &&
    grep -Fxq ram-copy /marble-net/sidecar-storage || fail isolated-ram-session
read -r disk < /marble-net/sidecar-userdata || fail userdata-identity
case "$disk" in ''|*[!a-zA-Z0-9_-]*) fail userdata-identity ;; esac
device=/dev/$disk
[ -b "$device" ] && [ "$(readlink -f /dev/disk/by-partlabel/userdata)" = "$device" ] || fail userdata-identity
[ "$(blockdev --getro "$device")" = 1 ] || fail userdata-not-readonly

exec 8>/run/marble-userdata-repair.lock
flock -n 8 || fail maintenance-in-flight
watchdog=marble-halium-ram-watchdog.service
backup_timer=marble-userdata-backup-return.timer
backup_return=marble-userdata-backup-return.service
stop=marble-halium-development-stop.service
if [ "$sha" = --direct ] || [ "$sha" = --direct-orphan-metadata ]; then
    long_watchdog=
    for process in /proc/[0-9]*; do
        [ "$(readlink "$process/cwd" 2>/dev/null || :)" = /marble-net/.watchdog ] || continue
        command_line=$(tr '\000' ' ' < "$process/cmdline" 2>/dev/null) || continue
        case "$command_line" in */busybox\ sleep\ 7200\ ) long_watchdog=${process##*/} ;; esac
    done
    [ -n "$long_watchdog" ] || fail extended-early-watchdog-required
    read -r uptime _ < /proc/uptime
    [ "${uptime%%.*}" -lt 6000 ] || fail maintenance-window-too-short
    systemctl stop "$watchdog" || fail suspend-normal-watchdog
    printf 'marble_userdata_direct_lease=ready|early_watchdog_pid=%s|seconds=7200\n' "$long_watchdog"
    set -- "$sha" "$device" "$bytes"
else
    systemctl is-active --quiet "$backup_timer" || fail missing-backup-lease
    [ "$(systemctl show -p ActiveState --value "$watchdog")" = inactive ] || fail normal-watchdog-still-active
    systemctl stop "$backup_timer" || fail suspend-backup-lease
    set -- "$device" "$bytes" "$sha"
fi

# Check for a return already scheduled before the timer was suspended.
for unit in "$backup_timer" "$backup_return" "$stop" reboot.target shutdown.target; do
    [ "$(systemctl show -p ActiveState --value "$unit")" = inactive ] || fail return-in-flight
done
jobs=$(systemctl list-jobs --no-legend --no-pager) || fail return-state
if printf '%s\n' "$jobs" | awk '$2 ~ /^(marble-userdata-backup-return\.service|marble-halium-development-stop\.service|reboot\.target|shutdown\.target)$/ { found = 1 } END { exit !found }'; then
    fail return-queued
fi

printf 'marble_userdata_repair=starting|boot_id=%s|run=%s\n' "$boot" "$run"
arm_return()
{
    systemd-run --quiet --collect --on-active=10min --unit=marble-userdata-repair-return \
        /usr/bin/systemctl start --no-block "$stop" &&
        systemctl is-active --quiet marble-userdata-repair-return.timer
}

if ! sh "$stage/repair-verified-ext4.sh" "$@"; then
    if ! grep -Fxq 'marble_ext4_repair=running|mode=automatic-offline-preen' "$stage/repair.log"; then
        arm_return || fail return-lease-unavailable
        fail rejected-before-write
    fi
    fail offline-repair
fi
arm_return || fail verified-but-return-lease-unavailable
printf 'marble_userdata_repair=ready|boot_id=%s|run=%s|userdata=unmounted-read-only|return_lease=active\n' "$boot" "$run"
