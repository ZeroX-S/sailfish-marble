#!/usr/bin/env python3
"""Stage and build adaptation-marble-hadk2-dualboot-0.1-17.aarch64.rpm with strict hygiene checks."""
from pathlib import Path
import hashlib
import os
import shutil
import subprocess
import sys

REPO_ROOT = Path(__file__).resolve().parents[3]
W22 = Path(os.environ.get('MARBLE_W22_DIR', 'work/wave22-pcie-s2idle-wow'))
W23 = Path(os.environ.get('MARBLE_W23_DIR', 'work/wave23-full-hardening'))
TOOLS = Path(os.environ.get('MARBLE_TOOLS_DIR', REPO_ROOT / 'hadk2/platform/tools'))

SETUP_ZRAM = """#!/bin/sh
set -eu

[ -d /sys/block/zram0 ] || exit 0
if grep -q '^/dev/zram0 ' /proc/swaps 2>/dev/null; then
    exit 0
fi

cur_size=$(cat /sys/block/zram0/disksize 2>/dev/null || echo 0)
if [ "$cur_size" != "0" ]; then
    echo 1 > /sys/block/zram0/reset
fi

if grep -q 'lzo-rle' /sys/block/zram0/comp_algorithm 2>/dev/null; then
    echo lzo-rle > /sys/block/zram0/comp_algorithm
fi

# 2 GiB compressed RAM swap (12 GiB physical RAM device)
echo 2147483648 > /sys/block/zram0/disksize
/sbin/mkswap -L marble-zram0 /dev/zram0 >/dev/null
/sbin/swapon -p 100 /dev/zram0
"""

MARBLE_ZRAM_SERVICE = """[Unit]
Description=Configure Marble 2 GiB ZRAM swap device
After=local-fs.target
ConditionPathExists=/sys/block/zram0

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/usr/libexec/marble-hadk2-dual/setup-zram

[Install]
WantedBy=multi-user.target
"""

ZRAM_SYSCTL = """# Marble Wave 23 ZRAM tuning (2 GiB lzo-rle on 12 GiB RAM)
vm.swappiness = 60
vm.page-cluster = 0
"""

GPIO_KEYS_UDEV_RULE = """# Marble gpio-keys only exports KEY_VOLUMEUP; prevent mce from writing KEY_CAMERA_FOCUS (EINVAL)
ACTION=="add|change", SUBSYSTEM=="platform", KERNEL=="gpio-keys", TEST=="disabled_keys", RUN+="/bin/chmod 0444 /sys/devices/platform/gpio-keys/disabled_keys"
"""

JOURNALD_CONF = """[Journal]
SyncIntervalSec=30s
SystemMaxUse=100M
"""


def sha256(p: Path) -> str:
    return hashlib.sha256(p.read_bytes()).hexdigest()


def main():
    os.environ['COPYFILE_DISABLE'] = '1'
    rpmbuild = W23 / 'rpmbuild-dualboot-19'
    if rpmbuild.exists():
        shutil.rmtree(rpmbuild)
    for d in ('BUILD', 'BUILDROOT', 'RPMS', 'SOURCES', 'SPECS', 'SRPMS'):
        (rpmbuild / d).mkdir(parents=True)

    payload = rpmbuild / 'SOURCES/payload'
    shutil.copytree(W22 / 'rpmbuild/SOURCES/payload', payload, symlinks=True)

    # Remove any accidental AppleDouble / .DS_Store files from copied tree
    for p in list(payload.rglob('._*')) + list(payload.rglob('.DS_Store')):
        p.unlink()

    # 1. Wave A1: install patched qcom-iris.ko into updates/
    iris_src = W23 / 'modules/qcom-iris.ko'
    assert iris_src.is_file(), f'Missing {iris_src}'
    iris_dst = payload / 'lib/modules/7.2.8-marble-hadk2/updates/qcom-iris.ko'
    shutil.copyfile(iris_src, iris_dst)
    os.chmod(iris_dst, 0o644)

    # 1b. Wave A4: install patched ipa.ko (SSR bounded GSI wait + command channel recovery)
    ipa_src = W23 / 'modules/ipa.ko'
    ipa_meta = (W23 / 'modules/ipa-meta.txt').read_text().splitlines()
    ipa_ko_sha, ipa_bid_sha = ipa_meta[0].strip(), ipa_meta[1].strip()
    assert ipa_src.is_file() and sha256(ipa_src) == ipa_ko_sha
    ipa_upd = payload / 'lib/modules/7.2.8-marble-hadk2/updates/ipa.ko'
    shutil.copyfile(ipa_src, ipa_upd)
    os.chmod(ipa_upd, 0o644)
    modem_ipa_dir = payload / 'usr/share/marble-hadk2-dual/modem-ipa'
    ipa_modem_dst = modem_ipa_dir / 'ipa.ko'
    shutil.copyfile(ipa_src, ipa_modem_dst)
    os.chmod(ipa_modem_dst, 0o644)
    old_ipa_sha_lines = (modem_ipa_dir / 'ipa.sha256').read_text().splitlines()
    new_ipa_sha_lines = []
    updated_ipa = 0
    for line in old_ipa_sha_lines:
        if line.endswith('  ipa.ko'):
            new_ipa_sha_lines.append(f'{ipa_ko_sha}  ipa.ko')
            updated_ipa += 1
        else:
            new_ipa_sha_lines.append(line)
    assert updated_ipa == 1
    (modem_ipa_dir / 'ipa.sha256').write_text('\n'.join(new_ipa_sha_lines) + '\n')
    (modem_ipa_dir / 'ipa-build-id.sha256').write_text(
        f'{ipa_bid_sha}  /sys/module/ipa/notes/.note.gnu.build-id\n'
    )
    os.chmod(modem_ipa_dir / 'ipa.sha256', 0o644)
    os.chmod(modem_ipa_dir / 'ipa-build-id.sha256', 0o644)

    # 2. Wave A3 (staged safely for RAM-boot verification, NOT auto-loaded yet):
    #    install gunyah_wdt.ko into /usr/share/marble-hadk2-dual/diag/
    wdt_src = W23 / 'modules/gunyah_wdt.ko'
    assert wdt_src.is_file(), f'Missing {wdt_src}'
    diag_dir = payload / 'usr/share/marble-hadk2-dual/diag'
    diag_dir.mkdir(parents=True, exist_ok=True)
    os.chmod(diag_dir, 0o755)
    wdt_dst = diag_dir / 'gunyah_wdt.ko'
    shutil.copyfile(wdt_src, wdt_dst)
    os.chmod(wdt_dst, 0o644)

    # 3. Wave A2: apply modem SSR crash-recovery patch + sha256 manifest + Restart=on-failure
    subprocess.run([sys.executable, str(W23 / 'patch-modem-ssr.py'), str(payload)], check=True)

    # Verify modem scripts syntax and modem.sha256 integrity
    sup_dir = payload / 'usr/libexec/marble-hadk2-dual/prod/marble-supervise'
    subprocess.run(['sh', '-n', str(sup_dir / 'modem-start')], check=True)
    subprocess.run(
        ['sh', '-n', str(payload / 'usr/libexec/marble-hadk2-dual/prod/marble-official/marble-halium-modem/modem-start')],
        check=True,
    )
    # Check sha256sum of every entry in modem.sha256
    for line in (sup_dir / 'modem.sha256').read_text().splitlines():
        if not line.strip():
            continue
        expected, rel = line.split(None, 1)
        rel_clean = rel.lstrip('*')
        target = (payload / rel_clean.lstrip('/')) if rel_clean.startswith('/') else (sup_dir / rel_clean)
        if not target.is_file():
            # Some entries in modem.sha256 point to external system files outside this RPM payload
            continue
        actual = sha256(target)
        assert actual == expected, f'Manifest mismatch for {rel}: {actual} != {expected}'

    # 4. Wave C: ZRAM service + sysctl
    setup_zram = payload / 'usr/libexec/marble-hadk2-dual/setup-zram'
    setup_zram.write_text(SETUP_ZRAM)
    os.chmod(setup_zram, 0o755)
    subprocess.run(['sh', '-n', str(setup_zram)], check=True)

    zram_unit = payload / 'usr/lib/systemd/system/marble-zram.service'
    zram_unit.write_text(MARBLE_ZRAM_SERVICE)
    os.chmod(zram_unit, 0o644)

    zram_link = payload / 'usr/lib/systemd/system/multi-user.target.wants/marble-zram.service'
    if zram_link.exists() or zram_link.is_symlink():
        zram_link.unlink()
    os.symlink('../marble-zram.service', zram_link)

    sysctl_dir = payload / 'etc/sysctl.d'
    sysctl_dir.mkdir(parents=True, exist_ok=True)
    os.chmod(sysctl_dir, 0o755)
    sysctl_file = sysctl_dir / '90-marble-zram.conf'
    sysctl_file.write_text(ZRAM_SYSCTL)
    os.chmod(sysctl_file, 0o644)

    # 5. Wave C: MCE gpio-keys disabled_keys EINVAL fix (read-only mode 0444)
    udev_dir = payload / 'etc/udev/rules.d'
    udev_dir.mkdir(parents=True, exist_ok=True)
    os.chmod(udev_dir, 0o755)
    udev_file = udev_dir / '95-marble-gpio-keys-ro.rules'
    udev_file.write_text(GPIO_KEYS_UDEV_RULE)
    os.chmod(udev_file, 0o644)

    # 6. Wave C: journald SyncIntervalSec=30s, SystemMaxUse=100M
    jconf = payload / 'etc/systemd/journald.conf.d/90-marble-sync.conf'
    jconf.write_text(JOURNALD_CONF)
    os.chmod(jconf, 0o644)

    # 7. Update spec from Release 16 -> 17
    spec_in = (W22 / 'rpmbuild/SPECS/adaptation-marble-hadk2-dualboot.spec').read_text()
    assert '\nRelease: 16\n' in spec_in
    spec = spec_in.replace('\nRelease: 16\n', '\nRelease: 19\n', 1)

    old_post_tail = "[ -d /run/systemd/system ] && systemctl try-restart systemd-journald >/dev/null 2>&1 || :\n"
    assert spec.count(old_post_tail) == 1
    new_post_tail = (
        "[ -d /run/systemd/system ] && systemctl try-restart systemd-journald >/dev/null 2>&1 || :\n"
        "if [ -d /run/systemd/system ]; then\n"
        "    [ -e /sys/devices/platform/gpio-keys/disabled_keys ] && chmod 0444 /sys/devices/platform/gpio-keys/disabled_keys 2>/dev/null || :\n"
        "    sysctl -p /etc/sysctl.d/90-marble-zram.conf >/dev/null 2>&1 || :\n"
        "    systemctl daemon-reload >/dev/null 2>&1 || :\n"
        "    systemctl start marble-zram.service >/dev/null 2>&1 || :\n"
        "fi\n"
    )
    spec = spec.replace(old_post_tail, new_post_tail, 1)

    # Insert new %files entries in sorted locations (never owning shared dirs)
    insertions = [
        (
            '%attr(0644,root,root) /etc/modprobe.d/95-marble-hadk2-camera-focus.conf\n',
            '%attr(0644,root,root) /etc/modprobe.d/95-marble-hadk2-camera-focus.conf\n'
            '%attr(0644,root,root) /etc/sysctl.d/90-marble-zram.conf\n'
            '%attr(0644,root,root) /etc/udev/rules.d/95-marble-gpio-keys-ro.rules\n',
        ),
        (
            '%attr(0644,root,root) /lib/modules/7.2.8-marble-hadk2/updates/q6prm-clocks.ko\n',
            '%attr(0644,root,root) /lib/modules/7.2.8-marble-hadk2/updates/ipa.ko\n'
            '%attr(0644,root,root) /lib/modules/7.2.8-marble-hadk2/updates/q6prm-clocks.ko\n'
            '%attr(0644,root,root) /lib/modules/7.2.8-marble-hadk2/updates/qcom-iris.ko\n',
        ),
        (
            '%attr(0644,root,root) /usr/lib/systemd/system/marble-official-ims.service.d/zzzz-marble-hadk2-dual.conf\n',
            '%attr(0644,root,root) /usr/lib/systemd/system/marble-official-ims.service.d/zzzz-marble-hadk2-dual.conf\n'
            '%attr(0644,root,root) /usr/lib/systemd/system/marble-zram.service\n',
        ),
        (
            '%attr(0755,root,root) /usr/lib/systemd/system/multi-user.target.wants/marble-hadk2-fastwake.service\n',
            '%attr(0755,root,root) /usr/lib/systemd/system/multi-user.target.wants/marble-hadk2-fastwake.service\n'
            '/usr/lib/systemd/system/multi-user.target.wants/marble-zram.service\n',
        ),
        (
            '%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/configure-fastwake\n',
            '%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/configure-fastwake\n'
            '%attr(0755,root,root) /usr/libexec/marble-hadk2-dual/setup-zram\n',
        ),
    ]
    for old_s, new_s in insertions:
        assert spec.count(old_s) == 1, f'Missing spec anchor: {old_s!r}'
        spec = spec.replace(old_s, new_s, 1)

    spec += (
        '%dir %attr(0755,root,root) /usr/share/marble-hadk2-dual/diag\n'
        '%attr(0644,root,root) /usr/share/marble-hadk2-dual/diag/gunyah_wdt.ko\n'
    )

    spec_path = rpmbuild / 'SPECS/adaptation-marble-hadk2-dualboot.spec'
    spec_path.write_text(spec)

    # Build RPM inside marble-hadk (Linux rpmbuild ensures clean root:root cpio + exact rpm4 format)
    # Stage tarball with COPYFILE_DISABLE=1 & --no-xattrs for clean transfer to marble-hadk
    tar_path = W23 / 'dualboot-19-src.tar'
    if tar_path.exists():
        tar_path.unlink()
    subprocess.run(
        ['tar', '--no-xattrs', '--no-mac-metadata', '-cf', str(tar_path), '-C', str(W23), 'rpmbuild-dualboot-19'],
        check=True,
    )
    subprocess.run(['limactl', 'shell', 'marble-hadk', '--', 'rm', '-rf', '/var/tmp/w23-dualboot19'], check=True)
    subprocess.run(['limactl', 'shell', 'marble-hadk', '--', 'mkdir', '-p', '/var/tmp/w23-dualboot19'], check=True)
    subprocess.run(['limactl', 'copy', str(tar_path), 'marble-hadk:/var/tmp/w23-dualboot19/src.tar'], check=True)
    subprocess.run(
        [
            'limactl', 'shell', 'marble-hadk', '--', 'bash', '-lc',
            'set -euo pipefail; '
            'tar -xf /var/tmp/w23-dualboot19/src.tar -C /var/tmp/w23-dualboot19; '
            'rpmbuild --target aarch64-linux '
            '--define "_topdir /var/tmp/w23-dualboot19/rpmbuild-dualboot-19" '
            '-bb /var/tmp/w23-dualboot19/rpmbuild-dualboot-19/SPECS/adaptation-marble-hadk2-dualboot.spec'
        ],
        check=True,
    )
    out_rpm = W23 / 'rpms/adaptation-marble-hadk2-dualboot-0.1-19.aarch64.rpm'
    out_rpm.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run(
        [
            'limactl', 'copy',
            'marble-hadk:/var/tmp/w23-dualboot19/rpmbuild-dualboot-19/RPMS/aarch64/adaptation-marble-hadk2-dualboot-0.1-19.aarch64.rpm',
            str(out_rpm),
        ],
        check=True,
    )
    tar_path.unlink()

    # Run packaging hygiene gate!
    subprocess.run([sys.executable, str(TOOLS / 'check-packaging-hygiene.py'), str(out_rpm)], check=True)
    print(f'DUALBOOT_19_RPM=OK path={out_rpm} size={out_rpm.stat().st_size} sha256={sha256(out_rpm)}')


if __name__ == '__main__':
    main()
