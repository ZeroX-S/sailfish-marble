#!/bin/sh
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
export MARBLE_USB_MODED_UDC=dummy_udc.0
q=/var/lib/marble-usb-qemu
g=/sys/kernel/config/usb_gadget/g1
variant=$(cat "$q/variant")
usb=com.meego.usb_moded

finish() {
    rc=$?
    trap - EXIT
    echo "MARBLE_USB_GUEST_EXIT=$rc"
    systemctl --failed --no-pager || :
    journalctl -b --no-pager -o short-monotonic -u usb-moded.service -u mce.service \
        -u policies-setup.service -u marble-camera-mdm.path -u marble-camera-mdm.service -u marble-usb-ecm.service -u marble-usb-ecm-fallback.service \
        -u marble-usb-developer-ssh.service -u marble-usb-developer-dhcp.service -u init-done.service || :
    journalctl -b _SYSTEMD_USER_UNIT=buteo-mtp.service --no-pager || :
    ls -l /dev/mtp /run/usb-moded || :
    userctl status buteo-mtp.service --no-pager || :
    dmesg | grep -Ei 'c[a-z]+_ether|dummy|configfs|functionfs|usb0|udc' | tail -100 || :
    systemctl --force poweroff
}
trap finish EXIT
set -x

wait_for() {
    for elapsed in $(seq 1 30); do
        if "$@"; then return 0; fi
        sleep 1
    done
    echo "timed out: $*" >&2
    return 1
}
is_mode() { /usr/sbin/usb_moded_util -q | grep -Fwq "$1"; }
set_mode() {
    /usr/sbin/usb_moded_util -s "$1" | tee /run/mode-request
    if grep -qi error /run/mode-request; then return 1; fi
    wait_for is_mode "$1"
}
usb_call() { busctl call "$usb" /com/meego/usb_moded "$usb" "$@"; }
mce_state() { busctl call com.nokia.mce /com/nokia/mce/request com.nokia.mce.request get_usb_cable_state; }
authorize_usb() {
    for entry in /sys/devices/platform/dummy_hcd.0/usb*/[0-9]*-*; do
        [ -f "$entry/idProduct" ] || continue
        [ "$(cat "$entry/idProduct")" = "$1" ] || continue
        echo 1 > "$entry/authorized"
        return
    done
    return 1
}
host_interface() {
    ip -o link | awk -F': ' '/link\/ether 02:00:00:4d:00:01 / {print $2}'
}
host_ready() { [ -n "$(host_interface)" ]; }
verify_host() {
    wait_for authorize_usb "$1"
    wait_for host_ready
    host_if=$(host_interface)
    ip netns add usbhost
    ip link set "$host_if" netns usbhost
    ip netns exec usbhost ip link set "$host_if" up
    ip netns exec usbhost udhcpc -f -q -n -t 5 -T 1 -i "$host_if" -s "$q/dhcp-client.sh"
    ip netns exec usbhost "$q/ssh-lib/ld-linux-aarch64.so.1" --library-path "$q/ssh-lib" "$q/ssh" \
        -o BatchMode=yes -o StrictHostKeyChecking=accept-new -o UserKnownHostsFile=/run/marble-usb-test-known-hosts \
        -o ConnectTimeout=5 -i "$q/client-key" -p 2222 root@192.168.231.1 "$2"
    ip netns exec usbhost ip link set "$host_if" down
    ip netns del usbhost
}
mode_of_socket() { [ "$(stat -c %a /usr/share/jolla-camera/marble.sock)" = "$1" ]; }
reject() {
    if "$@"; then echo "Unexpected success: $*" >&2; return 1; fi
}
function_bound() { [ -L "$g/configs/b.1/$1" ] && [ "$(cat "$g/UDC")" = dummy_udc.0 ]; }
usb_offline() {
    rm /run/marble-usb-cable
    udevadm trigger --action=change --subsystem-match=udc --sysname-match=dummy_udc.0
}
usb_online() {
    touch /run/marble-usb-cable
    udevadm trigger --action=change --subsystem-match=udc --sysname-match=dummy_udc.0
}
seat_ready() { loginctl list-sessions --no-legend | grep -Eq '100000 +defaultuser +seat0'; }
userctl() { "$q/helpers/systemctl-user" "$@"; }

verify_rescue() {
    wait_for systemctl is-active --quiet marble-usb-ecm.service
    reject systemctl is-active --quiet usb-moded.service
    test "$(cat "$g/UDC")" = dummy_udc.0
    test "$(cat "$g/idProduct")" = 0xd001
    test -L "$g/configs/b.1/acm.GS0"
    test -L "$g/configs/b.1/ecm.usb0"
    test ! -e /sys/kernel/config/usb_gadget/marble_rescue/UDC
    test "$(grep -xl dummy_udc.0 /sys/kernel/config/usb_gadget/*/UDC)" = "$g/UDC"
    wait_for systemctl is-active --quiet marble-usb-ecm-dhcp.service
    verify_host d001 'test -f /run/marble-usb-moded/fallback && uname -r'
}

grep -Fx VERSION_ID=5.3.0.22 /etc/sailfish-release
[ "$(uname -r)" = 5.10.245-gki-g992742f9cdcc ]
[ "$(cat /proc/1/comm)" = systemd ]
systemctl --version | grep '^systemd 238$'
grep '^CONFIG_USB_DUMMY_HCD=y' /proc/config.gz 2>/dev/null || zcat /proc/config.gz | grep '^CONFIG_USB_DUMMY_HCD=y'
test ! -d /config/usb_gadget
test -d /sys/class/udc/dummy_udc.0
if [ "$variant" = startup-failure ]; then
    verify_rescue
    echo MARBLE_USB_STARTUP_FAILURE_RECOVERY_PASS
    exit 0
fi
systemctl is-active usb-moded.service
reject systemctl is-active --quiet marble-usb-ecm.service
test ! -e /sys/kernel/config/usb_gadget/marble_rescue/UDC
busctl status "$usb"
udevadm info -q property -p /sys/class/udc/dummy_udc.0 | grep POWER_SUPPLY
rpm -q usb-moded sailfish-policy mce buteo-mtp-qt5
"$q/login-seat" &
wait_for seat_ready
loginctl list-sessions
test -n "$(loginctl show-seat seat0 -p ActiveSession --value)"
systemctl start user@100000.service
wait_for test -S /run/user/100000/systemd/private
userctl start dbus.socket
ls -l /run/user/100000/systemd /run/user/100000/dbus

if [ "$variant" = unconfirmed-trial ]; then
    wait_for is_mode developer_mode
    wait_for function_bound ecm.usb0
    test ! -e /etc/marble-usb-moded/confirmed
    verify_rescue
    test ! -e /etc/marble-usb-moded/confirmed
    echo MARBLE_USB_UNCONFIRMED_TRIAL_RECOVERY_PASS
    exit 0
fi

systemctl start policies-setup.service
systemctl show policies-setup.service -p Result -p ExecMainStatus
test "$(systemctl show policies-setup.service -p ExecMainStatus --value)" = 0
journalctl -b -u policies-setup.service -o cat --no-pager > /run/policy.log
reject grep -E 'camera policy file|ServiceUnknown|Failed to update' /run/policy.log
usb_call get_whitelisted_modes
test -S /usr/share/jolla-camera/marble.sock
wait_for mode_of_socket 660
test ! -e /var/lib/policy/policy.conf
printf '[policy]\nCameraEnabled=false\nUsbMtpEnabled=false\n' > /var/lib/policy/policy.conf
systemctl start policies-setup.service
wait_for mode_of_socket 600
usb_call get_whitelisted_modes > /run/usb-whitelist
reject grep -w mtp_mode /run/usb-whitelist
rm /var/lib/policy/policy.conf
systemctl start policies-setup.service
wait_for mode_of_socket 660
usb_call get_whitelisted_modes | grep -w mtp_mode
/usr/libexec/policy-updater CameraEnabled:0
wait_for mode_of_socket 600
denied=0
/usr/local/libexec/run-as-sailfish "$q/socket-probe" || denied=$?
test "$denied" = 13
systemctl restart marble-camera-hal.socket
wait_for mode_of_socket 600
/usr/libexec/policy-updater CameraEnabled:1
wait_for mode_of_socket 660
systemctl restart marble-camera-hal.socket
wait_for mode_of_socket 660
/usr/local/libexec/run-as-sailfish "$q/socket-probe"

wait_for is_mode developer_mode
set_mode developer_mode
wait_for function_bound ecm.usb0
/usr/local/libexec/marble-usb-controller check-network
wait_for systemctl is-active --quiet marble-usb-developer-ssh.service
wait_for systemctl is-active --quiet marble-usb-developer-dhcp.service
grep -F /usbmode.so /proc/$(pidof mce)/maps
mce_state
ip -o -4 addr show dev usb0
verify_host 0a02 'MARBLE_USB_MODED_UDC=dummy_udc.0 /usr/local/libexec/marble-usb-controller confirm && uname -r'
test -f /etc/marble-usb-moded/confirmed

/usr/libexec/policy-updater UsbMtpEnabled:0
usb_call get_whitelisted_modes > /run/usb-whitelist
reject grep -w mtp_mode /run/usb-whitelist
/usr/libexec/policy-updater UsbMtpEnabled:1
usb_call get_whitelisted_modes | grep -w mtp_mode
set_mode mtp_mode
wait_for function_bound ffs.mtp
[ ! -L "$g/configs/b.1/ecm.usb0" ]
grep ' /dev/mtp functionfs ' /proc/mounts
ls -l /dev/mtp/ep[0-3]
userctl is-active buteo-mtp.service
reject systemctl is-active --quiet marble-usb-developer-ssh.service
reject systemctl is-active --quiet marble-usb-developer-dhcp.service

set_mode charging_only
test ! -e /dev/mtp/ep0
reject userctl is-active --quiet buteo-mtp.service
ls -l "$g/configs/b.1/"
cat "$g/UDC"
test ! -L "$g/configs/b.1/ecm.usb0"
test ! -L "$g/configs/b.1/ffs.mtp"
if [ -L "$g/configs/b.1/mass_storage.usb0" ]; then
    test -z "$(cat "$g/functions/mass_storage.usb0/lun.0/file")"
    test "$(cat "$g/UDC")" = dummy_udc.0
    echo 'CHARGING_ONLY_EMPTY_LUN_UDC_BOUND' 
fi
set_mode connection_sharing
wait_for function_bound ecm.usb0
test "$(cat "$g/idProduct")" = 0x0a04
set_mode developer_mode
wait_for function_bound ecm.usb0
/usr/local/libexec/marble-usb-controller check-network
usb_offline
wait_for is_mode undefined
# Stock undefined maps to the empty charging LUN too.
test ! -L "$g/configs/b.1/ecm.usb0"
test "$(mce_state)" = 's "disconnected"'
usb_online
wait_for function_bound ecm.usb0
test "$(mce_state)" = 's "connected"'
verify_host 0a02 'uname -r'
systemctl kill -s KILL usb-moded.service
verify_rescue
echo QEMU_NETWORK_DHCP_AND_SSH_PASS
echo MARBLE_USB_GUEST_FUNCTIONS_PASS
