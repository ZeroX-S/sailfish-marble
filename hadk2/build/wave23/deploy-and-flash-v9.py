#!/usr/bin/env python3
"""Upgrade phone to dualboot-0.1-18, flash verified boot_a v9 (Slot A only), and run final cold-boot gate."""
from pathlib import Path
import hashlib
import os
import re
import shutil
import subprocess
import time

W23 = Path(os.environ.get('MARBLE_W23_DIR', Path(__file__).resolve().parent))
SSH_KEY = Path(os.environ.get('MARBLE_SSH_KEY', W23.parent / 'phone-halium-5326-dev/session_key'))
SSH_HOST = os.environ.get('MARBLE_SSH_HOST', '192.168.2.15')
FASTBOOT = os.environ.get('FASTBOOT', shutil.which('fastboot') or 'fastboot')
RPM18 = W23 / 'rpms/adaptation-marble-hadk2-dualboot-0.1-18.aarch64.rpm'
BOOT_V9 = W23 / 'boot-marble-7.2.8-hadk2-v9.img'
BOOT_V9_SHA = 'fd1a47dab3cfa54041e7f8e48ee647f00ac9b82f2ad3966dc6c46695eb108ba4'


def note(msg: str):
    print(msg, flush=True)


def ssh_run(host: str, cmd: str, timeout: int = 8):
    return subprocess.run(
        [
            'ssh', '-i', str(SSH_KEY),
            '-o', 'BatchMode=yes',
            '-o', f'ConnectTimeout={timeout}',
            '-o', 'ServerAliveInterval=5',
            '-o', 'ServerAliveCountMax=3',
            '-o', 'StrictHostKeyChecking=no',
            f'root@{host}', cmd,
        ],
        text=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
    )


def wait_ssh(timeout_s: int, exclude_boot: str | None = None):
    deadline = time.monotonic() + timeout_s
    while time.monotonic() < deadline:
        res = ssh_run(SSH_HOST, 'cat /proc/sys/kernel/random/boot_id', timeout=2)
        bid = res.stdout.strip()
        if res.returncode == 0 and re.fullmatch(r'[0-9a-f-]{36}', bid):
            if exclude_boot is None or bid != exclude_boot:
                return SSH_HOST, bid
        time.sleep(0.5)
    raise RuntimeError(f'SSH timeout after {timeout_s}s')


def fb(seconds: int, *args: str):
    return subprocess.run(
        ['perl', '-e', f'alarm {seconds}; exec @ARGV', FASTBOOT, *args],
        text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
    )


def wait_oem_fastboot(limit: int = 45):
    deadline = time.monotonic() + limit
    while time.monotonic() < deadline:
        res = fb(3, 'devices')
        ids = [l.split()[0] for l in res.stdout.splitlines() if len(l.split()) == 2 and l.split()[1] == 'fastboot']
        if len(ids) == 1:
            serial = ids[0]
            p = fb(3, '-s', serial, 'getvar', 'product').stdout
            u = fb(3, '-s', serial, 'getvar', 'unlocked').stdout
            s = fb(3, '-s', serial, 'getvar', 'current-slot').stdout
            if re.search(r'product:\s*marble\b', p) and re.search(r'unlocked:\s*yes\b', u) and re.search(r'current-slot:\s*a\b', s):
                return serial
        time.sleep(0.8)
    raise RuntimeError('OEM fastboot wait timeout (expected marble, unlocked=yes, slot=a)')


def main():
    assert RPM18.is_file()
    assert BOOT_V9.is_file() and hashlib.sha256(BOOT_V9.read_bytes()).hexdigest() == BOOT_V9_SHA

    note('[1/4] Waiting for live v9 RAM-boot phone over Wi-Fi to upgrade dualboot -> 0.1-18...')
    host, old_boot = wait_ssh(180)
    note(f'connected={host}|boot_id={old_boot}')

    # Hold short trap-guarded wakelock while copying & installing 0.1-18
    res = ssh_run(host, 'echo w23-upgrade > /sys/power/wake_lock && rm -rf /tmp/w23-18 && mkdir -p /tmp/w23-18', timeout=8)
    assert res.returncode == 0, res.stderr
    try:
        subprocess.run(
            [
                'scp', '-i', str(SSH_KEY),
                '-o', 'BatchMode=yes', '-o', 'ConnectTimeout=8', '-o', 'StrictHostKeyChecking=no',
                str(RPM18), f'root@{host}:/tmp/w23-18/',
            ],
            check=True,
        )
        install_cmd = (
            'set -euo pipefail; '
            'rpm -Uvh --test /tmp/w23-18/adaptation-marble-hadk2-dualboot-0.1-18.aarch64.rpm; '
            'rpm -Uvh /tmp/w23-18/adaptation-marble-hadk2-dualboot-0.1-18.aarch64.rpm; '
            'rm -rf /tmp/w23-18; '
            'rpm -V adaptation-marble-hadk2-dualboot adaptation-marble-dsme-temperature; '
            'sync; '
            'echo w23-upgrade > /sys/power/wake_unlock; '
            'echo UPGRADE_18_OK; '
            'nohup sh -c "sleep 1; systemctl reboot bootloader" >/dev/null 2>&1 &'
        )
        res = ssh_run(host, install_cmd, timeout=45)
        note(res.stdout.strip())
        assert res.returncode == 0 and 'UPGRADE_18_OK' in res.stdout, (res.returncode, res.stderr)
    except Exception:
        ssh_run(host, 'echo w23-upgrade > /sys/power/wake_unlock 2>/dev/null || true', timeout=4)
        raise

    note('[2/4] Waiting for OEM fastboot (Slot A verified, Slot B untouched)...')
    serial = wait_oem_fastboot(45)
    note('oem_fastboot=marble|unlocked=yes|current-slot=a')

    note('[3/4] Flashing permanent boot_a v9 (Slot A ONLY) and cold-rebooting...')
    fl = fb(40, '-s', serial, 'flash', 'boot_a', str(BOOT_V9))
    note(fl.stdout.replace(serial, '[device]').strip())
    assert fl.returncode == 0, 'fastboot flash boot_a failed'

    rb = fb(15, '-s', serial, 'reboot')
    note(rb.stdout.replace(serial, '[device]').strip())
    assert rb.returncode == 0, 'fastboot reboot failed'

    note('[4/4] Waiting for permanent boot_a v9 cold boot to come online...')
    time.sleep(25)
    host2, new_boot = wait_ssh(150, exclude_boot=old_boot)
    note(f'COLD_BOOT_ONLINE=OK|host={host2}|boot_id={new_boot}')

    gate_cmd = r'''
echo w23-gate > /sys/power/wake_lock
trap 'echo w23-gate > /sys/power/wake_unlock' EXIT
echo "=== 1. Kernel, Cmdline & RPMs ==="
uname -a
cat /proc/cmdline
uptime
rpm -q adaptation-marble-hadk2-dualboot adaptation-marble-dsme-temperature

echo "=== 2. Ordering Cycle & /tmp tmpfs Check ==="
echo "ordering_cycle_count=$(dmesg | grep -c 'ordering cycle' || true)"
findmnt -n -o TARGET,FSTYPE,OPTIONS /tmp 2>/dev/null || mount | grep ' on /tmp '

echo "=== 3. Systemd Health ==="
echo "sys_failed=$(systemctl --failed --no-legend | wc -l)"
systemctl --failed --no-legend || true
echo "user_failed=$(su - defaultuser -c 'XDG_RUNTIME_DIR=/run/user/100000 systemctl --user --failed --no-legend' 2>/dev/null | wc -l)"
su - defaultuser -c 'XDG_RUNTIME_DIR=/run/user/100000 systemctl --user is-active lipstick.service' 2>/dev/null || true
for u in marble-zram.service marble-halium-hwc2-session.service marble-halium-modem.service marble-halium-audio-prepare.service marble-halium-camera.service marble-halium-wlan-station.service marble-halium-bluetooth-device.service marble-hadk2-fastwake.service dsme.service mce.service ofono.service connman.service usb-moded.service; do
  printf "  %-42s %s\n" "$u" "$(systemctl is-active "$u" 2>/dev/null || true)"
done

echo "=== 4. DSME EPOLLWAKEUP, ZRAM, qcom-iris, disabled_keys ==="
DSME_PID=$(pidof dsme-server)
grep -E 'marble-(iphb|thermal)' "/proc/$DSME_PID/maps" | awk '{print $6}' | sort -u
grep -E 'tfd:.*events: 2' /proc/$DSME_PID/fdinfo/* 2>/dev/null | head -n 4
swapon --show
sysctl vm.swappiness vm.page-cluster
stat -c '%a %u:%g %n' /sys/devices/platform/gpio-keys/disabled_keys
modinfo -n qcom_iris
python3 - << "PY2"
import fcntl, os
fd = os.open("/dev/video0", os.O_RDWR | os.O_NONBLOCK)
buf = bytearray(104)
fcntl.ioctl(fd, 0x80685600, buf)
print("VIDEO0_QUERYCAP:", buf[0:16].split(b"\0")[0].decode(), "|", buf[16:48].split(b"\0")[0].decode())
os.close(fd)
PY2

echo "=== 5. Hardware Gates & v9 Error Counters ==="
iw dev wlan0 link 2>/dev/null | grep -E 'freq|signal' || true
dbus-send --system --print-reply --dest=org.ofono /ril_0 org.ofono.NetworkRegistration.GetProperties 2>/dev/null | grep -E 'Status|Technology|Strength' -A 1 || true
cat /sys/bus/i2c/devices/*/power/runtime_status 2>/dev/null | sort | uniq -c
aplay -l 2>/dev/null | grep '^card ' | head -n 4 || true
ls -la /sys/class/bluetooth/ 2>/dev/null || true
echo "dmesg_dmic_missing=$(dmesg | grep -c 'qcom,dmic-sample-rate dt entry missing' || true)"
echo "dmesg_dwc3_l2_err=$(dmesg | grep -c 'HS-PHY not in L2' || true)"
echo "dmesg_audit_lines=$(dmesg | grep -c 'audit(' || true)"

echo "=== 6. boot_a Readback Digest, RPM Verify & Rootfs Hygiene ==="
BOOT_A_SHA=$(head -c 34607104 /dev/disk/by-partlabel/boot_a | sha256sum | awk '{print $1}')
echo "boot_a_readback_sha256=$BOOT_A_SHA"
rpm -V adaptation-marble-hadk2-dualboot adaptation-marble-dsme-temperature && echo "RPM_VERIFY=CLEAN"
/usr/libexec/marble-hadk2-dual/check-rootfs-hygiene && echo "ROOTFS_HYGIENE=CLEAN"
'''
    res = ssh_run(host2, gate_cmd, timeout=45)
    note(res.stdout.strip())
    if res.returncode != 0:
        note('GATE_STDERR: ' + res.stderr)
        raise SystemExit(1)
    assert f'boot_a_readback_sha256={BOOT_V9_SHA}' in res.stdout, 'boot_a readback SHA mismatch!'
    assert 'ordering_cycle_count=0' in res.stdout, 'ordering cycle still present!'
    assert 'dmesg_dmic_missing=0' in res.stdout
    assert 'dmesg_dwc3_l2_err=0' in res.stdout
    assert 'dmesg_audit_lines=0' in res.stdout
    assert 'RPM_VERIFY=CLEAN' in res.stdout
    assert 'ROOTFS_HYGIENE=CLEAN' in res.stdout
    note('FINAL_PERMANENT_V9_COLD_BOOT_GATE=ALL_PASS')


if __name__ == '__main__':
    main()
