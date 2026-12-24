#!/usr/bin/env python3
"""Patch dualboot modem-start scripts for transient kernel SSR recovery + Restart=on-failure."""
from pathlib import Path
import hashlib
import subprocess
import sys
import tempfile


OLD_CLEANUP_STOP = """    if [ "$start_attempted" = 1 ] && [ "$(cat "$modem/state")" != offline ]; then
        "$bb" timeout -k 2 15 sh -c 'echo stop > "$1/state"' sh "$modem" || rc=1
    fi"""

NEW_CLEANUP_STOP = """    if [ "$start_attempted" = 1 ] && [ "$(cat "$modem/state" 2>/dev/null || :)" = running ]; then
        "$bb" timeout -k 2 15 sh -c 'echo stop > "$1/state"' sh "$modem" || rc=1
    fi"""

OLD_SUPERVISE_WATCH = """phase=supervise
systemd-notify --ready
printf 'marble_halium_modem=ready|boot_id=%s|slots=2|radioInterface=1.5\\n' "$boot"
# Begin Marble passive supervision
if [ -x /usr/libexec/marble-supervise/watcher ]; then
    /usr/libexec/marble-supervise/watcher --parent "$$" --pid "$rmtfs_pid" --pid "$primary_pid" --pid "$secondary_pid" --pid "$netmgr_pid" --state "$modem/state" --socket "$stage/netmgr/socket/netmgr_connect_socket" --unit "$slot1" --unit "$slot2" --unit "$netmgr_unit" --unit "$oem_tftp_unit" ${netd_unit:+--unit "$netd_unit"} </dev/null &
    marble_monitor_pid=$!
    wait "$marble_monitor_pid" || :
    unset marble_monitor_pid
fi
# End Marble passive supervision
while :; do
    kill -0 "$rmtfs_pid" "$primary_pid" "$secondary_pid" "$netmgr_pid"
    [ "$(cat "$modem/state")" = running ]
    [ -S "$stage/netmgr/socket/netmgr_connect_socket" ]
    for unit in "$slot1" "$slot2" "$netmgr_unit" "$oem_tftp_unit" $netd_unit; do
        systemctl is-active --quiet "$unit"
    done
    sleep 2
done"""

NEW_SUPERVISE_WATCH = """check_modem_helpers() {
    kill -0 "$rmtfs_pid" "$primary_pid" "$secondary_pid" "$netmgr_pid" || return 1
    [ -S "$stage/netmgr/socket/netmgr_connect_socket" ] || return 1
    for unit in "$slot1" "$slot2" "$netmgr_unit" "$oem_tftp_unit" $netd_unit; do
        systemctl is-active --quiet "$unit" || return 1
    done
}

wait_modem_ssr_recovery() {
    # Keep rmtfs, oem_tftp, and firmware_class.path alive across kernel remoteproc SSR
    # so modem.b* segments remain accessible instead of racing cleanup() -> -ENOENT.
    mstate=$(cat "$modem/state" 2>/dev/null || echo unknown)
    [ "$mstate" != running ] || return 0
    printf 'marble_halium_modem_ssr=waiting|state=%s|boot_id=%s\\n' "$mstate" "$boot" >&2
    for _ in $(seq 1 15); do
        check_modem_helpers || return 1
        sleep 2
        mstate=$(cat "$modem/state" 2>/dev/null || echo unknown)
        if [ "$mstate" = running ]; then
            printf 'marble_halium_modem_ssr=recovered|boot_id=%s\\n' "$boot" >&2
            return 0
        fi
    done
    printf 'marble_halium_modem_ssr=timeout|state=%s|boot_id=%s\\n' "$mstate" "$boot" >&2
    return 1
}

phase=supervise
systemd-notify --ready
printf 'marble_halium_modem=ready|boot_id=%s|slots=2|radioInterface=1.5\\n' "$boot"
# Begin Marble passive supervision (SSR-aware)
while :; do
    if [ -x /usr/libexec/marble-supervise/watcher ]; then
        /usr/libexec/marble-supervise/watcher --parent "$$" --pid "$rmtfs_pid" --pid "$primary_pid" --pid "$secondary_pid" --pid "$netmgr_pid" --state "$modem/state" --socket "$stage/netmgr/socket/netmgr_connect_socket" --unit "$slot1" --unit "$slot2" --unit "$netmgr_unit" --unit "$oem_tftp_unit" ${netd_unit:+--unit "$netd_unit"} </dev/null &
        marble_monitor_pid=$!
        wait "$marble_monitor_pid" || :
        unset marble_monitor_pid
    fi
    check_modem_helpers
    wait_modem_ssr_recovery
    [ -x /usr/libexec/marble-supervise/watcher ] || sleep 2
done
# End Marble passive supervision"""

OLD_SUPERVISE_LEGACY = """phase=supervise
systemd-notify --ready
printf 'marble_halium_modem=ready|boot_id=%s|slots=2|radioInterface=1.5\\n' "$boot"
while :; do
    kill -0 "$rmtfs_pid" "$primary_pid" "$secondary_pid" "$netmgr_pid"
    [ "$(cat "$modem/state")" = running ]
    [ -S "$stage/netmgr/socket/netmgr_connect_socket" ]
    for unit in "$slot1" "$slot2" "$netmgr_unit" "$oem_tftp_unit" $netd_unit; do
        systemctl is-active --quiet "$unit"
    done
    sleep 2
done"""

NEW_SUPERVISE_LEGACY = """check_modem_helpers() {
    kill -0 "$rmtfs_pid" "$primary_pid" "$secondary_pid" "$netmgr_pid" || return 1
    [ -S "$stage/netmgr/socket/netmgr_connect_socket" ] || return 1
    for unit in "$slot1" "$slot2" "$netmgr_unit" "$oem_tftp_unit" $netd_unit; do
        systemctl is-active --quiet "$unit" || return 1
    done
}

wait_modem_ssr_recovery() {
    mstate=$(cat "$modem/state" 2>/dev/null || echo unknown)
    [ "$mstate" != running ] || return 0
    printf 'marble_halium_modem_ssr=waiting|state=%s|boot_id=%s\\n' "$mstate" "$boot" >&2
    for _ in $(seq 1 15); do
        check_modem_helpers || return 1
        sleep 2
        mstate=$(cat "$modem/state" 2>/dev/null || echo unknown)
        if [ "$mstate" = running ]; then
            printf 'marble_halium_modem_ssr=recovered|boot_id=%s\\n' "$boot" >&2
            return 0
        fi
    done
    printf 'marble_halium_modem_ssr=timeout|state=%s|boot_id=%s\\n' "$mstate" "$boot" >&2
    return 1
}

phase=supervise
systemd-notify --ready
printf 'marble_halium_modem=ready|boot_id=%s|slots=2|radioInterface=1.5\\n' "$boot"
while :; do
    check_modem_helpers
    wait_modem_ssr_recovery
    sleep 2
done"""

MODEM_UNIT_DROPIN = """[Unit]
StartLimitIntervalSec=300
StartLimitBurst=5

[Service]
ExecStart=
ExecStart=/usr/libexec/marble-hadk2-dual/dispatch/marble-halium-modem-ExecStart0 modem
Restart=on-failure
RestartSec=5s
"""


def sha256_file(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def patch_payload(payload_root: Path) -> None:
    sup_modem = payload_root / "usr/libexec/marble-hadk2-dual/prod/marble-supervise/modem-start"
    leg_modem = payload_root / "usr/libexec/marble-hadk2-dual/prod/marble-official/marble-halium-modem/modem-start"
    sha_manifest = payload_root / "usr/libexec/marble-hadk2-dual/prod/marble-supervise/modem.sha256"
    dropin = payload_root / "usr/lib/systemd/system/marble-halium-modem.service.d/zzzz-marble-hadk2-dual.conf"

    for p, old_sup, new_sup in (
        (sup_modem, OLD_SUPERVISE_WATCH, NEW_SUPERVISE_WATCH),
        (leg_modem, OLD_SUPERVISE_LEGACY, NEW_SUPERVISE_LEGACY),
    ):
        text = p.read_text()
        assert text.count(OLD_CLEANUP_STOP) == 1, f"{p}: missing OLD_CLEANUP_STOP"
        assert text.count(old_sup) == 1, f"{p}: missing old supervise block"
        text = text.replace(OLD_CLEANUP_STOP, NEW_CLEANUP_STOP, 1).replace(old_sup, new_sup, 1)
        p.write_text(text)
        subprocess.run(["sh", "-n", str(p)], check=True)

    # Update modem.sha256 entries for the two modified scripts while preserving all other hashes
    new_lines = []
    updated = 0
    for line in sha_manifest.read_text().splitlines():
        if not line.strip():
            continue
        old_hash, rel = line.split(None, 1)
        if rel == "/usr/libexec/marble-hadk2-dual/prod/marble-supervise/modem-start":
            new_lines.append(f"{sha256_file(sup_modem)}  {rel}")
            updated += 1
        elif rel == "/usr/libexec/marble-hadk2-dual/prod/marble-official/marble-halium-modem/modem-start":
            new_lines.append(f"{sha256_file(leg_modem)}  {rel}")
            updated += 1
        else:
            new_lines.append(line)
    assert updated == 2, f"Expected 2 sha256 updates, got {updated}"
    sha_manifest.write_text("\n".join(new_lines) + "\n")

    dropin.write_text(MODEM_UNIT_DROPIN)
    print("MODEM_SSR_PATCH=OK updated_sha256=2")


if __name__ == "__main__":
    patch_payload(Path(sys.argv[1]))
