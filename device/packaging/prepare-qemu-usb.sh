#!/usr/bin/env bash
set -euo pipefail
root=${1:?missing QEMU fixture root}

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
ExecStart=/bin/sh -ec 'test -d /sys/class/udc/dummy_udc.0; udevadm trigger --action=change --subsystem-match=udc --sysname-match=dummy_udc.0; udevadm settle'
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
RULE
