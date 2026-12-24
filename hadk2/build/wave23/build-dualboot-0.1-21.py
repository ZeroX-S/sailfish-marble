#!/usr/bin/env python3
"""Build adaptation-marble-hadk2-dualboot-0.1-21.aarch64.rpm with:
- Wave A6 msm_kgsl.ko (log non-fatal 0x10008e07/0x12144 AHB error once per boot at info level)
  installed via /etc/depmod.d/10-marble-overrides.conf + marble-overrides/msm_kgsl.ko
  and synchronized in /usr/share/marble-hadk2-dual/hwc2/gpu/msm_kgsl.ko + hwc2.sha256
- Wave A6 journald tuning: SystemMaxUse=200M, SystemMaxFileSize=16M, SyncIntervalSec=30s
"""
from pathlib import Path
import hashlib
import os
import shutil
import subprocess

REPO_ROOT = Path(__file__).resolve().parents[3]
W23 = Path(os.environ.get("MARBLE_W23_DIR", "work/wave23-full-hardening"))
TOOLS = Path(os.environ.get("MARBLE_TOOLS_DIR", REPO_ROOT / "hadk2/platform/tools"))

DEPMOD_OVERRIDE = """# Prefer Marble adaptation override modules over stock updates/ modules
override msm_kgsl 7.2.8-marble-hadk2 marble-overrides
"""

JOURNALD_CONF = """[Journal]
SyncIntervalSec=30s
SystemMaxUse=200M
SystemMaxFileSize=16M
"""


def sha256(p: Path) -> str:
    return hashlib.sha256(p.read_bytes()).hexdigest()


def main():
    src20 = W23 / "rpmbuild-dualboot-20"
    dst21 = W23 / "rpmbuild-dualboot-21"
    if dst21.exists():
        shutil.rmtree(dst21)
    shutil.copytree(src20, dst21, symlinks=True)

    payload = dst21 / "SOURCES/payload"

    # 1. Stage patched msm_kgsl.ko in marble-overrides/ + depmod.d override
    kgsl_ko = W23 / "modules/msm_kgsl.ko"
    assert kgsl_ko.is_file(), f"Missing {kgsl_ko}"
    kgsl_hash = sha256(kgsl_ko)

    override_dir = payload / "lib/modules/7.2.8-marble-hadk2/marble-overrides"
    override_dir.mkdir(parents=True, exist_ok=True)
    os.chmod(override_dir, 0o755)
    dst_override_ko = override_dir / "msm_kgsl.ko"
    shutil.copy2(kgsl_ko, dst_override_ko)
    os.chmod(dst_override_ko, 0o644)

    depmod_dir = payload / "etc/depmod.d"
    depmod_dir.mkdir(parents=True, exist_ok=True)
    os.chmod(depmod_dir, 0o755)
    depmod_conf = depmod_dir / "10-marble-overrides.conf"
    depmod_conf.write_text(DEPMOD_OVERRIDE)
    os.chmod(depmod_conf, 0o644)

    # 2. Sync HWC2 bundle copy of msm_kgsl.ko and hwc2.sha256
    dst_hwc2_ko = payload / "usr/share/marble-hadk2-dual/hwc2/gpu/msm_kgsl.ko"
    assert dst_hwc2_ko.is_file()
    shutil.copy2(kgsl_ko, dst_hwc2_ko)
    os.chmod(dst_hwc2_ko, 0o644)

    hwc2_sha = payload / "usr/share/marble-hadk2-dual/hwc2.sha256"
    new_lines = []
    updated = 0
    for line in hwc2_sha.read_text().splitlines():
        if not line.strip():
            continue
        _, rel = line.split(None, 1)
        if rel == "gpu/msm_kgsl.ko":
            new_lines.append(f"{kgsl_hash}  {rel}")
            updated += 1
        else:
            new_lines.append(line)
    assert updated == 1
    hwc2_sha.write_text("\n".join(new_lines) + "\n")
    os.chmod(hwc2_sha, 0o644)

    # Verify all 10 entries in hwc2.sha256
    hwc2_root = payload / "usr/share/marble-hadk2-dual/hwc2"
    for line in hwc2_sha.read_text().splitlines():
        h, rel = line.split(None, 1)
        t = hwc2_root / rel
        assert t.is_file() and sha256(t) == h, f"hwc2.sha256 mismatch: {rel}"

    # 3. Update 90-marble-sync.conf (SystemMaxUse=200M, SystemMaxFileSize=16M)
    jconf = payload / "etc/systemd/journald.conf.d/90-marble-sync.conf"
    assert jconf.is_file()
    jconf.write_text(JOURNALD_CONF)
    os.chmod(jconf, 0o644)

    # 4. Update spec: Release 20 -> 21 and add new %files entries
    spec_path = dst21 / "SPECS/adaptation-marble-hadk2-dualboot.spec"
    spec = spec_path.read_text()
    assert "\nRelease: 20\n" in spec
    spec = spec.replace("\nRelease: 20\n", "\nRelease: 21\n", 1)

    anchor_etc = "%attr(0644,root,root) /etc/modprobe.d/95-marble-hadk2-camera-focus.conf\n"
    assert spec.count(anchor_etc) == 1
    spec = spec.replace(
        anchor_etc,
        "%attr(0644,root,root) /etc/depmod.d/10-marble-overrides.conf\n" + anchor_etc,
        1,
    )

    anchor_mod = "%attr(0644,root,root) /lib/modules/7.2.8-marble-hadk2/updates/ath11k.ko\n"
    assert spec.count(anchor_mod) == 1
    spec = spec.replace(
        anchor_mod,
        "%dir %attr(0755,root,root) /lib/modules/7.2.8-marble-hadk2/marble-overrides\n"
        "%attr(0644,root,root) /lib/modules/7.2.8-marble-hadk2/marble-overrides/msm_kgsl.ko\n"
        + anchor_mod,
        1,
    )
    spec_path.write_text(spec)

    # 5. Tar cleanly without macOS metadata and build RPM inside marble-hadk
    env = os.environ.copy()
    env["COPYFILE_DISABLE"] = "1"
    tar_path = W23 / "dualboot-21-src.tar"
    if tar_path.exists():
        tar_path.unlink()
    subprocess.run(
        ["tar", "--no-xattrs", "--no-mac-metadata", "-cf", str(tar_path), "-C", str(W23), "rpmbuild-dualboot-21"],
        check=True,
        env=env,
    )

    subprocess.run(["limactl", "shell", "marble-hadk", "--", "rm", "-rf", "/var/tmp/w23-dualboot21"], check=True)
    subprocess.run(["limactl", "shell", "marble-hadk", "--", "mkdir", "-p", "/var/tmp/w23-dualboot21"], check=True)
    subprocess.run(["limactl", "copy", str(tar_path), "marble-hadk:/var/tmp/w23-dualboot21/src.tar"], check=True)
    subprocess.run([
        "limactl", "shell", "marble-hadk", "--", "bash", "-lc",
        "set -euo pipefail; cd /var/tmp/w23-dualboot21; tar -xf src.tar; "
        "rpmbuild --define '_topdir /var/tmp/w23-dualboot21/rpmbuild-dualboot-21' "
        "--target aarch64-linux -bb rpmbuild-dualboot-21/SPECS/adaptation-marble-hadk2-dualboot.spec"
    ], check=True)

    rpm_out = W23 / "rpms/adaptation-marble-hadk2-dualboot-0.1-21.aarch64.rpm"
    subprocess.run([
        "limactl", "copy",
        "marble-hadk:/var/tmp/w23-dualboot21/rpmbuild-dualboot-21/RPMS/aarch64/adaptation-marble-hadk2-dualboot-0.1-21.aarch64.rpm",
        str(rpm_out),
    ], check=True)
    subprocess.run(["limactl", "shell", "marble-hadk", "--", "rm", "-rf", "/var/tmp/w23-dualboot21"], check=True)
    tar_path.unlink()

    # 6. Run packaging hygiene gate
    subprocess.run(["python3", str(TOOLS / "check-packaging-hygiene.py"), str(rpm_out)], check=True)
    print(f"DUALBOOT_21_OK rpm={rpm_out} size={rpm_out.stat().st_size} sha256={sha256(rpm_out)}")


if __name__ == "__main__":
    main()
