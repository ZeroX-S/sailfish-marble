#!/usr/bin/env python3
"""Build adaptation-marble-hadk2-dualboot-0.1-20.aarch64.rpm with:
- Wave A5 modem-start post-SSR recovery (short wakelock + rmnet_ipa0 UP + IMS try-restart + ofono re-online)
- Wave A5 qcom-iris.ko v2 (fix IRIS_CORE_ERROR clobber & core->lock/disable_irq AB-BA deadlock)
"""
from pathlib import Path
import hashlib
import os
import shutil
import subprocess
import sys

REPO_ROOT = Path(__file__).resolve().parents[3]
W23 = Path(os.environ.get("MARBLE_W23_DIR", "work/wave23-full-hardening"))
TOOLS = Path(os.environ.get("MARBLE_TOOLS_DIR", REPO_ROOT / "hadk2/platform/tools"))

OLD_SSR_FN = """wait_modem_ssr_recovery() {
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
}"""

OLD_SSR_FN_LEGACY = """wait_modem_ssr_recovery() {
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
}"""

NEW_SSR_FN = """ssr_wakelock_held=0
acquire_ssr_wakelock() {
    if [ -w /sys/power/wake_lock ] && printf 'marble-modem-ssr\\n' > /sys/power/wake_lock 2>/dev/null; then
        ssr_wakelock_held=1
    fi
}
release_ssr_wakelock() {
    if [ "${ssr_wakelock_held:-0}" = 1 ] && [ -w /sys/power/wake_unlock ]; then
        printf 'marble-modem-ssr\\n' > /sys/power/wake_unlock 2>/dev/null || :
    fi
    ssr_wakelock_held=0
}

ofono_prop() {
    "$bb" timeout -k 1 5 dbus-send --system --print-reply --dest=org.ofono "$1" "$2" 2>/dev/null || :
}

ofono_bool_true() {
    printf '%s\\n' "$1" | awk -v key="$2" '
        $0 ~ ("string \"" key "\"") { found=1; next }
        found && /boolean true/ { ok=1; exit }
        found && /boolean false/ { ok=0; exit }
        END { exit !ok }'
}

ofono_str_val() {
    printf '%s\\n' "$1" | awk -v key="$2" '
        $0 ~ ("string \"" key "\"") { found=1; next }
        found && /string "/ {
            sub(/^.*string "/, ""); sub(/".*$/, ""); print; exit
        }'
}

reconcile_ofono_post_ssr() {
    # After kernel SSR, qcrilNrd often settles in Radio Off(0)/LPM while ofono
    # still believes Online=true and stays stuck in Status=searching forever.
    # Only cycle modems that are already Powered=true, Online=true, and SIM Present=true
    # (never override Airplane/Flight Mode where Online=false).
    command -v dbus-send >/dev/null 2>&1 || return 0
    systemctl is-active --quiet ofono.service || return 0
    for m in /ril_0 /ril_1; do
        mprops=$(ofono_prop "$m" org.ofono.Modem.GetProperties)
        [ -n "$mprops" ] || continue
        ofono_bool_true "$mprops" Powered || continue
        ofono_bool_true "$mprops" Online || continue
        sprops=$(ofono_prop "$m" org.ofono.SimManager.GetProperties)
        ofono_bool_true "$sprops" Present || continue
        nprops=$(ofono_prop "$m" org.ofono.NetworkRegistration.GetProperties)
        nst=$(ofono_str_val "$nprops" Status)
        if [ "$nst" = registered ] || [ "$nst" = roaming ]; then
            printf 'marble_halium_modem_ssr_ofono=ok|modem=%s|status=%s\\n' "$m" "$nst" >&2
            continue
        fi
        printf 'marble_halium_modem_ssr_ofono=reonline|modem=%s|prev_status=%s\\n' "$m" "${nst:-none}" >&2
        "$bb" timeout -k 1 8 dbus-send --system --print-reply --dest=org.ofono "$m" \
            org.ofono.Modem.SetProperty string:"Online" variant:boolean:false >/dev/null 2>&1 || :
        sleep 2
        for _ in 1 2 3; do
            mprops=$(ofono_prop "$m" org.ofono.Modem.GetProperties)
            if ofono_bool_true "$mprops" Online; then
                break
            fi
            "$bb" timeout -k 1 8 dbus-send --system --print-reply --dest=org.ofono "$m" \
                org.ofono.Modem.SetProperty string:"Online" variant:boolean:true >/dev/null 2>&1 || :
            sleep 2
        done
        for _ in 1 2 3 4 5 6; do
            nprops=$(ofono_prop "$m" org.ofono.NetworkRegistration.GetProperties)
            nst=$(ofono_str_val "$nprops" Status)
            if [ "$nst" = registered ] || [ "$nst" = roaming ]; then
                break
            fi
            sleep 2
        done
        printf 'marble_halium_modem_ssr_ofono=done|modem=%s|status=%s\\n' "$m" "${nst:-none}" >&2
    done
}

wait_modem_ssr_recovery() {
    # Keep rmtfs, oem_tftp, and firmware_class.path alive across kernel remoteproc SSR
    # so modem.b* segments remain accessible instead of racing cleanup() -> -ENOENT.
    mstate=$(cat "$modem/state" 2>/dev/null || echo unknown)
    [ "$mstate" != running ] || return 0
    acquire_ssr_wakelock
    printf 'marble_halium_modem_ssr=waiting|state=%s|boot_id=%s\\n' "$mstate" "$boot" >&2
    recovered=0
    for _ in $(seq 1 15); do
        if ! check_modem_helpers; then
            release_ssr_wakelock
            return 1
        fi
        sleep 2
        mstate=$(cat "$modem/state" 2>/dev/null || echo unknown)
        if [ "$mstate" = running ]; then
            recovered=1
            break
        fi
    done
    if [ "$recovered" != 1 ]; then
        printf 'marble_halium_modem_ssr=timeout|state=%s|boot_id=%s\\n' "$mstate" "$boot" >&2
        release_ssr_wakelock
        return 1
    fi
    printf 'marble_halium_modem_ssr=recovered|boot_id=%s\\n' "$boot" >&2
    # ipa_modem_start() recreates rmnet_ipa0 administratively DOWN after SSR;
    # bring it back UP before IMS/ofono resume.
    for _ in $(seq 1 20); do
        [ ! -e /sys/class/net/rmnet_ipa0/ifindex ] || break
        sleep 0.5
    done
    if [ -e /sys/class/net/rmnet_ipa0/ifindex ] && ip link set dev rmnet_ipa0 up 2>/dev/null; then
        printf 'marble_halium_modem_ssr_ipa=up|interface=rmnet_ipa0\\n' >&2
    else
        printf 'marble_halium_modem_ssr_ipa=warn|interface=rmnet_ipa0\\n' >&2
    fi
    # Keep CPU awake briefly so qcrilNrd finishes QMI/PDC post-SSR re-init instead
    # of stalling in s2idle, then refresh IMS and reconcile ofono Online state.
    sleep 4
    if systemctl is-active --quiet marble-official-ims.service; then
        "$bb" timeout -k 2 20 systemctl try-restart marble-official-ims.service >/dev/null 2>&1 || :
    fi
    sleep 2
    reconcile_ofono_post_ssr || :
    release_ssr_wakelock
    return 0
}"""

OLD_CLEANUP_HEAD = """cleanup() {
    rc=$?
    trap - 0 HUP INT TERM"""

NEW_CLEANUP_HEAD = """cleanup() {
    rc=$?
    trap - 0 HUP INT TERM
    if [ "${ssr_wakelock_held:-0}" = 1 ] && [ -w /sys/power/wake_unlock ]; then
        printf 'marble-modem-ssr\\n' > /sys/power/wake_unlock 2>/dev/null || :
    fi"""


def sha256(p: Path) -> str:
    return hashlib.sha256(p.read_bytes()).hexdigest()


def main():
    src19 = W23 / "rpmbuild-dualboot-19"
    dst20 = W23 / "rpmbuild-dualboot-20"
    if dst20.exists():
        shutil.rmtree(dst20)
    shutil.copytree(src19, dst20, symlinks=True)

    payload = dst20 / "SOURCES/payload"

    # 1. Update qcom-iris.ko v2
    iris_ko = W23 / "modules/qcom-iris.ko"
    assert iris_ko.is_file()
    dst_iris = payload / "lib/modules/7.2.8-marble-hadk2/updates/qcom-iris.ko"
    shutil.copy2(iris_ko, dst_iris)
    os.chmod(dst_iris, 0o644)

    # 2. Patch both modem-start scripts & update modem.sha256
    sup_modem = payload / "usr/libexec/marble-hadk2-dual/prod/marble-supervise/modem-start"
    leg_modem = payload / "usr/libexec/marble-hadk2-dual/prod/marble-official/marble-halium-modem/modem-start"
    sha_manifest = payload / "usr/libexec/marble-hadk2-dual/prod/marble-supervise/modem.sha256"

    for p, old_fn in ((sup_modem, OLD_SSR_FN), (leg_modem, OLD_SSR_FN_LEGACY)):
        txt = p.read_text()
        assert txt.count(OLD_CLEANUP_HEAD) == 1, f"{p}: missing OLD_CLEANUP_HEAD"
        assert txt.count(old_fn) == 1, f"{p}: missing OLD_SSR_FN"
        txt = txt.replace(OLD_CLEANUP_HEAD, NEW_CLEANUP_HEAD, 1).replace(old_fn, NEW_SSR_FN, 1)
        p.write_text(txt)
        os.chmod(p, 0o755)
        subprocess.run(["sh", "-n", str(p)], check=True)

    new_lines = []
    updated = 0
    for line in sha_manifest.read_text().splitlines():
        if not line.strip():
            continue
        _, rel = line.split(None, 1)
        if rel == "/usr/libexec/marble-hadk2-dual/prod/marble-supervise/modem-start":
            new_lines.append(f"{sha256(sup_modem)}  {rel}")
            updated += 1
        elif rel == "/usr/libexec/marble-hadk2-dual/prod/marble-official/marble-halium-modem/modem-start":
            new_lines.append(f"{sha256(leg_modem)}  {rel}")
            updated += 1
        else:
            new_lines.append(line)
    assert updated == 2
    sha_manifest.write_text("\n".join(new_lines) + "\n")
    os.chmod(sha_manifest, 0o644)

    # Verify all hashes in modem.sha256 that live inside payload
    for line in sha_manifest.read_text().splitlines():
        h, rel = line.split(None, 1)
        t = payload / rel.lstrip("/")
        if t.is_file():
            assert sha256(t) == h, f"Mismatch {rel}"

    # 3. Bump spec Release 19 -> 20
    spec_path = dst20 / "SPECS/adaptation-marble-hadk2-dualboot.spec"
    spec = spec_path.read_text()
    assert "\nRelease: 19\n" in spec
    spec = spec.replace("\nRelease: 19\n", "\nRelease: 20\n", 1)
    spec_path.write_text(spec)

    # 4. Tar without macOS metadata and build RPM inside marble-hadk
    env = os.environ.copy()
    env["COPYFILE_DISABLE"] = "1"
    tar_path = W23 / "dualboot-20-src.tar"
    if tar_path.exists():
        tar_path.unlink()
    subprocess.run(
        ["tar", "--no-xattrs", "--no-mac-metadata", "-cf", str(tar_path), "-C", str(W23), "rpmbuild-dualboot-20"],
        check=True,
        env=env,
    )

    subprocess.run(["limactl", "shell", "marble-hadk", "--", "rm", "-rf", "/var/tmp/w23-dualboot20"], check=True)
    subprocess.run(["limactl", "shell", "marble-hadk", "--", "mkdir", "-p", "/var/tmp/w23-dualboot20"], check=True)
    subprocess.run(["limactl", "copy", str(tar_path), "marble-hadk:/var/tmp/w23-dualboot20/src.tar"], check=True)
    subprocess.run([
        "limactl", "shell", "marble-hadk", "--", "bash", "-lc",
        "set -euo pipefail; cd /var/tmp/w23-dualboot20; tar -xf src.tar; "
        "rpmbuild --define '_topdir /var/tmp/w23-dualboot20/rpmbuild-dualboot-20' "
        "--target aarch64-linux -bb rpmbuild-dualboot-20/SPECS/adaptation-marble-hadk2-dualboot.spec"
    ], check=True)

    rpm_out = W23 / "rpms/adaptation-marble-hadk2-dualboot-0.1-20.aarch64.rpm"
    subprocess.run([
        "limactl", "copy",
        "marble-hadk:/var/tmp/w23-dualboot20/rpmbuild-dualboot-20/RPMS/aarch64/adaptation-marble-hadk2-dualboot-0.1-20.aarch64.rpm",
        str(rpm_out),
    ], check=True)
    subprocess.run(["limactl", "shell", "marble-hadk", "--", "rm", "-rf", "/var/tmp/w23-dualboot20"], check=True)
    tar_path.unlink()

    # 5. Run packaging hygiene gate
    subprocess.run(["python3", str(TOOLS / "check-packaging-hygiene.py"), str(rpm_out)], check=True)
    print(f"DUALBOOT_20_OK rpm={rpm_out} size={rpm_out.stat().st_size} sha256={sha256(rpm_out)}")


if __name__ == "__main__":
    main()
