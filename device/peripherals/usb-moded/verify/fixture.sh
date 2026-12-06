#!/bin/sh
set -eu
# Skip probing the empty LUN. The pinned dummy USB host can panic on URB teardown.
for hub in /sys/devices/platform/dummy_hcd.0/usb*; do
    [ -f "$hub/authorized_default" ] || continue
    echo 0 > "$hub/authorized_default"
done
touch /run/marble-hardware /run/marble-usb-cable
install -d /run/systemd/boot-status /run/user-session
touch /run/user-session/user-init-done.flag
udevadm trigger --action=change --subsystem-match=udc --sysname-match=dummy_udc.0
udevadm settle
