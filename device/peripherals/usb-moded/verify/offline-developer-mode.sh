#!/bin/sh
# Run only against the expendable HVF guest, after the clean-image audit.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
export MARBLE_USB_MODED_UDC=dummy_udc.0
gadget=/sys/kernel/config/usb_gadget/g1
lock=org.nemomobile.devicelock
lock_iface=org.nemomobile.lipstick.devicelock
fixtures=$(dirname "$0")

wait_for() {
    for second in $(seq 1 25); do
        if "$@"; then return 0; fi
        sleep 1
    done
    printf 'USB fixture timed out waiting for %s\n' "$*" >&2
    /usr/sbin/usb_moded_util -q >&2 || :
    loginctl list-sessions --no-legend >&2 || :
    journalctl -b -u usb-moded.service -u connman.service -u marble-usb-developer-dhcp.service \
        --no-pager -n 65 >&2 || :
    return 1
}

mode_is() { /usr/sbin/usb_moded_util -q | grep -Fwq "$1"; }
usb_online() {
    test -e /run/marble-hvf-usb-cable
    udevadm info -q property -p /sys/class/udc/dummy_udc.0 | grep -Fxq POWER_SUPPLY_ONLINE=1
}
network_is_ready() {
    mode_is developer_mode &&
        /usr/local/libexec/marble-usb-controller check-network &&
        systemctl is-active --quiet marble-usb-developer-dhcp.service &&
        test ! -e /run/marble-usb-moded/fallback
}
lock_is() { [ "$(busctl call "$lock" /devicelock "$lock_iface" state)" = "i $1" ]; }
seat_has_user() {
    loginctl list-sessions --no-legend | grep -Eq '100000 +defaultuser +seat0' &&
        test -n "$(loginctl show-seat seat0 -p ActiveSession --value)"
}

test -d /sys/class/udc/dummy_udc.0
tr '\000' '\n' < /proc/device-tree/compatible | grep -Fxq linux,dummy-virt
test -e /run/systemd/boot-status/init-done

set -- /var/lib/jolla-developer-mode/preloaded/jolla-developer-mode-*.rpm
test "$#" = 1
rpm -q jolla-developer-mode-preload nemo-password-manager openssh-server PackageKit
if rpm -q jolla-developer-mode; then exit 1; fi
preload=$1
nevra=$(rpm -qp --qf '%{NAME}-%{VERSION}-%{RELEASE}.%{ARCH}\n' "$preload")
test "$nevra" = jolla-developer-mode-0.6.25-1.5.14.jolla.aarch64

# Register the active user the same way as the dedicated USB HVF fixture
# when the release audit starts its user manager without a local VT.
if ! seat_has_user; then
    "$fixtures/usb-login-seat" &
    seat_pid=$!
    trap 'kill "$seat_pid" 2>/dev/null || :' EXIT
fi
wait_for seat_has_user

# Start USB with an already-connected cable and the stock Device Lock daemon
# already locked. Submit the fixture PIN through the normal QML API.
encpartition=/usr/lib64/qt5/plugins/devicelock/encpartition
wait_for lock_is 0
if "$encpartition" --is-set lockcode; then exit 1; fi
"$encpartition" --set-code '' 864209
printf '[desktop]\nnemo\\devicelock\\automatic_locking=254\n' \
    > /usr/share/lipstick/devicelock/devicelock_settings.conf
systemctl restart sailfish-devicelock-encsfa-fpd.service
wait_for lock_is 1
systemctl stop usb-moded.service
touch /run/marble-hvf-usb-cable
udevadm trigger --action=change --subsystem-match=udc --sysname-match=dummy_udc.0
wait_for usb_online
systemctl start usb-moded.service
wait_for mode_is charging_only
test ! -L "$gadget/configs/b.1/ecm.usb0"
/usr/local/libexec/run-as-sailfish env HOME=/home/defaultuser USER=defaultuser \
    XDG_RUNTIME_DIR=/run/user/100000 "$fixtures/usb-unlock"
wait_for lock_is 0
wait_for network_is_ready
echo MARBLE_USB_DEVICELOCK_UNLOCK_WITHOUT_REPLUG_PASS
test "$(cat "$gadget/idProduct")" = 0x0a02
usb_pid=$(systemctl show usb-moded.service -p MainPID --value)
test "$usb_pid" -gt 0

sha256sum "$preload"
# A local RPM transaction has no repository or network dependency. Execute
# its scriptlets, including the original usb-moded and ConnMan reloads.
rpm -Uvh "$preload"
test "$(rpm -q --qf '%{NAME}-%{VERSION}-%{RELEASE}.%{ARCH}\n' jolla-developer-mode)" = "$nevra"
rpm -V jolla-developer-mode
systemctl reload usb-moded.service
wait_for network_is_ready
test "$(systemctl show usb-moded.service -p MainPID --value)" = "$usb_pid"

# The reload retains the current profile. Re-enter it to exercise the
# newly loaded files and its legacy post-enumeration DHCP job.
/usr/sbin/usb_moded_util -s charging_only
wait_for mode_is charging_only
test ! -L "$gadget/configs/b.1/ecm.usb0"
/usr/sbin/usb_moded_util -s developer_mode
wait_for network_is_ready
test "$(cat "$gadget/idProduct")" = 0x0a02
wait_for systemctl is-active --quiet udhcpd.service
test "$(systemctl show udhcpd.service -p MainPID --value)" = 0
test "$(systemctl show udhcpd.service -p SubState --value)" = exited
test ! -e /run/usb-moded/udhcpd.conf
test "$(systemctl show usb-moded.service -p MainPID --value)" = "$usb_pid"
systemctl is-active --quiet connman.service
iptables-save -t filter > /run/marble-usb-firewall.rules
grep -E -- '-s 192\.168\.231\.2/32 -d 192\.168\.231\.1/32 -i usb0 -p tcp -m tcp --dport 22 -j ACCEPT$' \
    /run/marble-usb-firewall.rules
echo 'MARBLE_OFFLINE_DEVELOPER_MODE_USB_RELOAD_PASS'
