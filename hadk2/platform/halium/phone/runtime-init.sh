#!/bin/sh
set -eu
export PATH=/usr/bin:/usr/sbin:/bin:/sbin

test "$$" -eq 1
for directory in proc sys dev marble-net; do
    mountpoint -q "/$directory"
done
test -f /marble-net/www/status
test -x /marble-halium-qemu-witness
test -f /marble-halium-qemu-release

mount -t tmpfs -o mode=0755,nosuid,nodev tmpfs /run
touch /run/marble-halium-enable /run/marble-halium-dedicated-kernel
for name in kernel/kptr_restrict vm/mmap_rnd_bits vm/mmap_rnd_compat_bits; do
    printf '%s %s\n' "$name" "$(cat "/proc/sys/$name")" >> /run/marble-halium-qemu-sysctls
done

services=/etc/systemd/system
reboot_flags='--force --force'
if [ -s /marble-net/sidecar-root ]; then
    # systemd switches here at shutdown so the nested root can release userdata.
    exitrd=/run/initramfs
    loop=$(findmnt -nr -o SOURCE --target /)
    case "$loop" in /dev/loop[0-9]*) test -b "$loop" ;; *) exit 1 ;; esac
    mkdir -p "$exitrd/dev" "$exitrd/oldroot" "$exitrd/proc" "$exitrd/run" "$exitrd/sys"
    install -m 0755 /marble-net/.watchdog/busybox "$exitrd/busybox"
    install -m 0755 /marble-net/.watchdog/sidecar-shutdown "$exitrd/shutdown"
    printf '%s\n' "${loop##*/}" > "$exitrd/sidecar-loop"
    install -m 0644 /marble-net/sidecar-userdata "$exitrd/sidecar-userdata"
    if [ -f /marble-net/sidecar-storage ]; then
        install -m 0644 /marble-net/sidecar-storage "$exitrd/sidecar-storage"
    fi
    services=/run/systemd/system
    reboot_flags=--no-block
    mkdir -p "$services"
    if [ -d /marble-debug/systemd ]; then cp -a /marble-debug/systemd/. "$services/"; fi
fi
target=marble-halium-qemu.target
watchdog=260
if [ -x /marble-debug/serve-ssh ]; then
    target=marble-halium-development.target
    watchdog=1600
    touch /marble-net/session-kept
    cat > "$services/$target" <<'UNIT'
[Unit]
Description=Marble Halium RAM development session
DefaultDependencies=no
Wants=marble-halium-debug-ssh.service
UNIT
    cat > "$services/marble-halium-debug-ssh.service" <<'UNIT'
[Unit]
Description=Key-only SSH on Marble USB ECM for RAM diagnostics
DefaultDependencies=no

[Service]
ExecStart=/marble-debug/serve-ssh
StandardOutput=null
StandardError=null
UNIT
fi
mkdir -p "$services/marble-halium-qemu-witness.service.d"
cat > "$services/marble-halium-qemu-witness.service.d/90-usb-report.conf" <<'UNIT'
[Service]
Environment=MARBLE_HALIUM_WITNESS_REPORT=/marble-net/www/halium.log
StandardInput=null
StandardOutput=null
StandardError=null
TimeoutStartSec=140
UNIT
cat > "$services/marble-halium-ram-watchdog.service" <<UNIT
[Unit]
Description=Return from the Marble Halium RAM test if startup stalls
DefaultDependencies=no

[Service]
ExecStart=/bin/sh -c 'sleep $watchdog; exec /usr/bin/systemctl $reboot_flags reboot'
UNIT
mkdir -p "$services/$target.wants"
ln -s ../marble-halium-ram-watchdog.service \
    "$services/$target.wants/marble-halium-ram-watchdog.service"

monitor_units()
{
    busybox=/marble-net/.watchdog/busybox
    read -r uptime _ < /proc/uptime
    deadline=$((${uptime%%.*} + 260))
    while read -r uptime _ < /proc/uptime && [ "${uptime%%.*}" -lt "$deadline" ]; do
        printf 'marble_halium_runtime_units|uptime=%s\n' "$uptime"
        "$busybox" timeout 1 /usr/bin/systemctl --no-pager show \
            -p Id -p ActiveState -p SubState -p Result -p MainPID -p ExecMainCode -p ExecMainStatus \
            mount-android.service systemd-udev-settle.service \
            droid-hal-init.service marble-halium-qemu-witness.service || :
        "$busybox" sleep 1
    done
}
monitor_units </dev/null >/marble-net/www/runtime.log 2>&1 &
exec /usr/lib/systemd/systemd --system --unit="$target"
