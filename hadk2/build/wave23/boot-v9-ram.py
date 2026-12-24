#!/usr/bin/env python3
"""Two-stage U-Boot RAM-boot launcher for Marble Wave 23 v9 (never writes boot_a or boot_b)."""
from pathlib import Path
import hashlib
import os
import re
import shutil
import subprocess
import sys
import time

W23 = Path(os.environ.get('MARBLE_W23_DIR', Path(__file__).resolve().parent))
WORK = Path(os.environ.get('MARBLE_WORK_DIR', W23.parent))
STAGE1 = Path(os.environ.get(
    'MARBLE_STAGE1_IMG',
    WORK / 'release-staging-20261220/retained/wave11i-ui-audio-ozwpswhz/readonly-rescue/stage1-bootstrap/result/stage1-abl-post-usb.img',
))
STAGE1_SHA = '8baddcae203703bf45baa19ae97ec844893d3d00d4a6d7cbb55798819acb05ea'
SSH_KEY = Path(os.environ.get('MARBLE_SSH_KEY', WORK / 'phone-halium-5326-dev/session_key'))
SSH_HOSTS = tuple(
    h.strip() for h in os.environ.get('MARBLE_SSH_HOSTS', '192.168.2.15').split(',') if h.strip()
)
FASTBOOT = os.environ.get('FASTBOOT', shutil.which('fastboot') or 'fastboot')


def note(msg: str):
    print(msg, flush=True)


def fb(seconds: int, *args: str):
    return subprocess.run(
        ['perl', '-e', f'alarm {seconds}; exec @ARGV', FASTBOOT, *args],
        text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
    )


def devices(seconds: int = 3):
    res = fb(seconds, 'devices')
    if res.returncode:
        return None
    return [
        line.split()[0] for line in res.stdout.splitlines()
        if len(line.split()) == 2 and line.split()[1] == 'fastboot'
    ]


def wait_for(limit: int, checks: list[tuple[str, str]]):
    deadline = time.monotonic() + limit
    while time.monotonic() < deadline:
        ids = devices()
        if ids and len(ids) > 1:
            raise RuntimeError('multiple fastboot devices')
        if ids:
            serial, = ids
            ok = True
            for key, pat in checks:
                res = fb(3, '-s', serial, 'getvar', key)
                if res.returncode or not re.search(pat, res.stdout, re.M):
                    ok = False
                    break
            if ok:
                return serial
        time.sleep(0.8)
    raise RuntimeError('fastboot identity timeout')


def ssh_cmd(host: str, cmd: str, timeout: int = 6):
    return subprocess.run(
        [
            'ssh', '-i', str(SSH_KEY),
            '-o', 'BatchMode=yes',
            '-o', f'ConnectTimeout={timeout}',
            '-o', 'StrictHostKeyChecking=no',
            f'root@{host}', cmd,
        ],
        text=True, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
    )


def get_identity():
    for host in SSH_HOSTS:
        res = ssh_cmd(host, 'cat /proc/sys/kernel/random/boot_id; uname -r; uname -v; cat /proc/cmdline', timeout=5)
        lines = [l.strip() for l in res.stdout.splitlines() if l.strip()]
        if res.returncode == 0 and len(lines) >= 4 and re.fullmatch(r'[0-9a-f-]{36}', lines[0]):
            return host, lines[0], lines[1], lines[2], lines[3]
    return None


def fb_cmd(label: str, limit: int, target: str, *args: str):
    note('starting=' + label)
    res = fb(limit, '-s', target, *args)
    out = res.stdout.replace(target, '[device]')
    for line in out.splitlines():
        note('  ' + line)
    if res.returncode:
        raise RuntimeError(f'{label} returned {res.returncode}')
    note('completed=' + label)


def main():
    stage2 = Path(sys.argv[1]) if len(sys.argv) > 1 else (W23 / 'stage2-hadk2-v9-ram.img')
    assert STAGE1.is_file() and hashlib.sha256(STAGE1.read_bytes()).hexdigest() == STAGE1_SHA
    assert stage2.is_file() and stage2.stat().st_size == 33562624, stage2
    note(f'stage2={stage2.name}|sha256={hashlib.sha256(stage2.read_bytes()).hexdigest()[:16]}')

    # Check if already in fastboot or booted in SFOS
    ids = devices()
    old_boot = None
    if not ids:
        ident = get_identity()
        assert ident, 'Phone not reachable via SSH or fastboot'
        host, old_boot, rel, ver, _ = ident
        note(f'old_host={host}|old_boot={old_boot}|rel={rel}|ver={ver}')
        ssh_cmd(host, 'sync; nohup sh -c "sleep 1; systemctl reboot bootloader" >/dev/null 2>&1 &', timeout=6)

    boundary = 'oem-fastboot'
    try:
        oem = wait_for(40, [
            ('product', r'^(?:\(bootloader\) )?product:\s*marble\s*$'),
            ('unlocked', r'^(?:\(bootloader\) )?unlocked:\s*yes\s*$'),
        ])
        note('oem_fastboot=marble|unlocked=yes')
        boundary = 'stage1-boot'
        fb_cmd(boundary, 20, oem, 'boot', str(STAGE1))
        boundary = 'u-boot-fastboot'
        ub = wait_for(25, [('version-bootloader', r'version-bootloader:\s*U-Boot.*2026\.10')])
        note('secondary_fastboot=U-Boot_2026.10')
        boundary = 'stage2-stage'
        fb_cmd(boundary, 35, ub, 'stage', str(stage2))
        boundary = 'stage2-continue'
        fb_cmd(boundary, 15, ub, 'continue')
        boundary = 'ssh-return'
        time.sleep(25)
        deadline = time.monotonic() + 140
        while time.monotonic() < deadline:
            ident = get_identity()
            if ident and ident[1] != old_boot:
                host, new_boot, rel, ver, cmdline = ident
                has_v9 = ('oops=panic' in cmdline) and ('audit=0' in cmdline)
                no_ignore = ('clk_ignore_unused' not in cmdline) and ('pd_ignore_unused' not in cmdline) and ('regulator_ignore_unused' not in cmdline)
                note(f'BOOT_RETURNED=OK|host={host}|boot={new_boot}|rel={rel}|ver={ver}')
                note(f'CMDLINE_CHECK: has_v9={has_v9}|no_ignore_unused={no_ignore}')
                return
            time.sleep(4)
        raise RuntimeError('SSH did not return within 165s after stage2 continue')
    except Exception as exc:
        note(f'BOOT_FAILED|stage={boundary}|error={exc}')
        raise SystemExit(1)


if __name__ == '__main__':
    main()
