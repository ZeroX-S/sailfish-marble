#!/bin/sh
# Configure the temporary Sailfish root, then continue through the phone runtime init.
set -eu
export PATH=/usr/bin:/usr/sbin:/bin:/sbin

[ "$$" = 1 ]
release=$(uname -r)
[ "$release" = 7.2.8 ]
sidecar=no
case "$(findmnt -nr -o FSTYPE --target /)" in
    tmpfs) ;;
    ext4)
        [ -s /marble-net/sidecar-root ]
        sidecar=yes
        ;;
    *) exit 1 ;;
esac
if [ "$sidecar" = no ] && ! /marble-debug/audio-group > /marble-net/www/audio-group.log 2>&1; then
    printf '%s\n' '<4>marble_ram_audio_group=blocked|see=/marble-net/www/audio-group.log' > /dev/kmsg
fi
# Use the mount helper from the current boot bundle.
mount_helper=/usr/bin/droid/marble-halium-mount.sh
[ -f "$mount_helper" ] && [ ! -L "$mount_helper" ]
modules=/usr/lib/modules/$release
[ -s "/marble-debug/kernel-modules/$release/modules.dep" ]
[ ! -L "$modules" ]
if [ "$sidecar" = yes ]; then
    mount --bind /marble-debug/halium-mount "$mount_helper"
    mkdir -p "$modules"
    mount --bind "/marble-debug/kernel-modules/$release" "$modules"
else
    install -m 0755 /marble-debug/halium-mount "$mount_helper"
    [ ! -e "$modules" ]
    mv -- "/marble-debug/kernel-modules/$release" "$modules"
    rmdir /marble-debug/kernel-modules
fi

if [ -x /marble-debug/rescue-ssh ]; then
    /marble-net/.watchdog/busybox sh /marble-debug/rescue-ssh prepare
fi

install_firmware()
{
    cd /marble-debug/firmware || return 1
    sha256sum -c SHA256SUMS >/dev/null || return 1
    while read -r hash path; do
        [ -n "$hash" ] || return 1
        destination=/lib/firmware/${path#./}
        [ ! -L "$destination" ] || return 1
        if [ -e "$destination" ]; then
            cmp -s "$path" "$destination" || return 1
        else
            install -D -m 0644 "$path" "$destination" || return 1
        fi
    done < SHA256SUMS
}
if [ -f /marble-debug/firmware/SHA256SUMS ]; then
    if (install_firmware); then firmware=ready; else firmware=blocked; fi
    printf '<5>marble_mainline_halium_firmware=%s|scope=ram-root\n' "$firmware" > /dev/kmsg
fi

prepare_android_kmsg()
{
    directory=/marble-net/android-kmsg
    conf=/usr/share/marble-halium/android.conf
    [ -f "$conf" ] && [ ! -L "$conf" ] || return 1
    if [ "$sidecar" = yes ]; then
        install -m 0644 "$conf" /marble-debug/android.conf || return 1
        mount --bind /marble-debug/android.conf "$conf" || return 1
    fi
    mkdir "$directory" || return 1
    mount -t tmpfs -o size=2m,nr_inodes=8,mode=0700,nosuid,nodev,noexec tmpfs "$directory" || return 1
    install -m 0600 /dev/null "$directory/capture" || return 1
    [ -f "$directory/capture" ] && [ ! -L "$directory/capture" ] || return 1
    printf 'lxc.mount.entry = %s dev/kmsg none bind,create=file 0 0\n' "$directory/capture" >> "$conf"
}
if [ -f /marble-debug/capture-android-kmsg ]; then
    if prepare_android_kmsg; then capture=ready; else capture=blocked; fi
    printf '<5>marble_mainline_halium_android_kmsg=%s|scope=ram-file\n' "$capture" > /dev/kmsg
fi

services=/etc/systemd/system
if [ "$sidecar" = yes ]; then services=/marble-debug/systemd; fi
mkdir -p "$services/marble-halium-development.target.d" "$services/marble-halium-ram-watchdog.service.d" \
    "$services/marble-halium-debug-ssh.service.d" "$services/droid-hal-init.service.d" \
    "$services/mount-android.service.d"
if [ -f /marble-debug/require-matching-wlan-module ]; then
    mkdir -p "$services/marble-halium-wlan-station.service.d"
    cat > "$services/marble-halium-wlan-station.service.d/90-matching-kernel.conf" <<'UNIT'
[Unit]
ConditionPathExists=/run/marble-halium-matching-wlan-module
UNIT
fi
cat > "$services/marble-halium-development.target.d/90-halium.conf" <<'UNIT'
[Unit]
Wants=droid-hal-init.service marble-halium-qemu-witness.service marble-halium-development-diagnostics.service marble-halium-rescue-ssh.service
UNIT
cat > "$services/marble-halium-debug-ssh.service.d/90-usb-pin.conf" <<'UNIT'
[Service]
ExecStartPost=/marble-debug/development-diagnostics pin
UNIT
cat > "$services/droid-hal-init.service.d/95-ram-diagnostics.conf" <<'UNIT'
[Service]
StandardOutput=file:/marble-net/www/droid-hal-init.log
StandardError=inherit
UNIT
cat > "$services/marble-halium-rescue-ssh.service" <<'UNIT'
[Unit]
Description=Authenticated RAM shell for Marble startup recovery
DefaultDependencies=no
After=marble-halium-debug-ssh.service
Before=mount-android.service
ConditionPathExists=/marble-debug/rescue-accounts/passwd

[Service]
ExecStart=/marble-net/.watchdog/busybox sh /marble-debug/rescue-ssh start
LimitCORE=0
StandardOutput=null
StandardError=journal
UNIT
cat > "$services/mount-android.service.d/95-ram-diagnostics.conf" <<'UNIT'
[Service]
StandardOutput=file:/marble-net/www/mount-android.log
StandardError=inherit
UNIT
cat > "$services/marble-halium-development-diagnostics.service" <<'UNIT'
[Unit]
Description=Capture Halium init and device diagnostics on USB ECM
DefaultDependencies=no
Before=droid-hal-init.service

[Service]
ExecStart=/marble-debug/development-diagnostics capture
UNIT
cat > "$services/marble-halium-ram-watchdog.service.d/90-rollback.conf" <<'UNIT'
[Service]
ExecStart=
ExecStart=/bin/sh -ec 'sleep 1500; if [ -f /marble-net/persistent-boot ] && [ -f /marble-net/persistent-ready ]; then exit 0; fi; : > /marble-net/watchdog-expired || :; exec /usr/bin/systemctl start --no-block marble-halium-development-stop.service'
UNIT
cat > "$services/marble-halium-development-stop.service" <<'UNIT'
[Unit]
Description=Stop and verify the temporary Marble Halium session before reboot
DefaultDependencies=no

[Service]
Type=oneshot
ExecStart=/marble-halium-qemu-witness stop
TimeoutStartSec=135
UNIT

if [ -f /marble-net/persistent-boot ]; then
    cat > "$services/marble-halium-persistent-core.service" <<'UNIT'
[Unit]
Description=Verify installed packages for the autonomous Marble session
DefaultDependencies=no
After=marble-halium-debug-ssh.service
Before=mount-android.service

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/marble-debug/persistent-core
TimeoutStartSec=45
UNIT
    for unit in mount-android.service marble-halium-hwc2-prepare.service \
        marble-halium-physical-radio@typec.service marble-halium-physical-radio@wlan.service; do
        mkdir -p "$services/$unit.d"
        cat > "$services/$unit.d/90-persistent-core.conf" <<'UNIT'
[Unit]
Requires=marble-halium-persistent-core.service
After=marble-halium-persistent-core.service
UNIT
    done
    cat > "$services/marble-halium-development.target.d/95-persistent-core.conf" <<'UNIT'
[Unit]
Wants=marble-halium-persistent-core.service marble-halium-physical-radio@typec.service marble-halium-wlan-station.service
UNIT
    mkdir -p "$services/marble-halium-qemu-witness.service.d"
    cat > "$services/marble-halium-qemu-witness.service.d/95-persistent-session.conf" <<'UNIT'
[Service]
TimeoutStartSec=240
UNIT
fi

exec /marble-debug/runtime-init
