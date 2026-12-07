#!/usr/bin/env bash
set -euo pipefail
root=${1:?missing QEMU fixture root}
scripts=$(cd -- "$(dirname -- "$0")" && pwd)
fixtures=${2:-}

# Expose the guest's dummy USB controller without enabling hardware services.
install -d "$root/etc/systemd/system/usb-moded.service.d" "$root/etc/usb-moded" "$root/etc/udev/rules.d"
cat > "$root/etc/systemd/system/usb-moded.service.d/zz-hvf-udc.conf" <<'UNIT'
[Unit]
ConditionPathExists=
ConditionPathExists=/sys/class/udc/dummy_udc.0
ConditionPathExists=/etc/marble-usb-moded/enabled
ConditionPathExists=!/run/marble-usb-moded/fallback
Requires=marble-hvf-usb.service
After=marble-hvf-usb.service
[Service]
Environment=MARBLE_USB_MODED_UDC=dummy_udc.0
UNIT
cat > "$root/etc/systemd/system/marble-hvf-usb.service" <<'UNIT'
[Unit]
Description=Provide offline USB cable state for dummy_udc.0
DefaultDependencies=no
After=local-fs.target systemd-udevd.service
Requires=systemd-udevd.service
[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/bin/sh -ec 'test -d /sys/class/udc/dummy_udc.0; for hub in /sys/devices/platform/dummy_hcd.0/usb*; do if test -f "$$hub/authorized_default"; then echo 0 > "$$hub/authorized_default"; fi; done; udevadm trigger --action=change --subsystem-match=udc --sysname-match=dummy_udc.0; udevadm settle'
UNIT
cat > "$root/etc/usb-moded/99-hvf-udc.ini" <<'CFG'
[configfs]
gadget_udc_device = dummy_udc.0
[udev]
path = /sys/class/udc/dummy_udc.0
subsystem = udc
CFG
cat > "$root/etc/udev/rules.d/99-hvf-usb-power.rules" <<'RULE'
SUBSYSTEM=="udc", KERNEL=="dummy_udc.0", ENV{POWER_SUPPLY_ONLINE}="0", ENV{POWER_SUPPLY_TYPE}="USB"
SUBSYSTEM=="udc", KERNEL=="dummy_udc.0", TEST=="/run/marble-hvf-usb-cable", ENV{POWER_SUPPLY_ONLINE}="1"
RULE
for unit in marble-usb-developer-dhcp marble-usb-developer-ssh; do
    install -d "$root/etc/systemd/system/$unit.service.d"
    printf '[Service]\nEnvironment=MARBLE_USB_MODED_UDC=dummy_udc.0\n' > "$root/etc/systemd/system/$unit.service.d/zz-hvf-udc.conf"
done
if [ -n "$fixtures" ]; then
    install -d "$root/etc/marble-hvf"
    install -m 0755 "$scripts/../peripherals/usb-moded/verify/offline-developer-mode.sh" \
        "$fixtures/usb-login-seat" "$fixtures/usb-unlock" "$root/etc/marble-hvf/"
fi
