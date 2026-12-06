#!/bin/sh
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
check=/var/lib/marble-qemu-check
finish() {
    rc=$?
    trap - EXIT
    echo "marble_qemu_exit=$rc"
    if [ "$rc" != 0 ]; then
        systemctl --failed --no-pager || :
        journalctl -b -u policies-setup.service -u ohmd.service -u systemd-modules-load.service -u marble-hal-mounts -u sailjaild --no-pager -n 120 || :
    fi
    systemctl --force poweroff
}
trap finish EXIT
grep -Fx VERSION_ID=5.3.0.22 /etc/sailfish-release
grep -Fx userdata /run/marble-root-mode
grep -Fx _a /run/marble-slot-suffix
[ "$(uname -r)" = 5.10.245-gki-g992742f9cdcc ]
systemctl --version | grep '^systemd 238$'
[ "$(cat /proc/1/comm)" = systemd ]
[ "$(findmnt -no LABEL /)" = sailfish-root ]
systemctl is-active marble-hal-mounts.service
[ -z "$(lsblk -nr -o PARTLABEL | grep -x super || :)" ]
dmsetup table marble-hal-standalone-verified | grep -E 'verity .*70e28e01fa257f93f442547dc485b83d09e52cd55414e61088e3237d10c697c2'
for name in system vendor system_ext; do
    findmnt -n "/mnt/marble-hal/$name"
    [ "$(findmnt -no FSTYPE "/mnt/marble-hal/$name")" = erofs ]
    findmnt -no OPTIONS "/mnt/marble-hal/$name" | grep -Eq '^ro[, ]'
done
echo 'marble_guest_hal=pass|source=standalone|super=absent'
rpm -V $(cat "$check/marble-packages.txt")
rpm -Va 'sailjail*' 'firejail*' 'mesa-llvmpipe-*'
echo 'marble_guest_rpm_verify=pass|scope=marble,sailjail,firejail,mesa-llvmpipe'
rpm -Va > /run/marble-qemu-rpm-va || :
cat /run/marble-qemu-rpm-va
rpm -qf /usr/lib64/libEGL.so.1 /usr/lib64/libGLESv2.so.2
(cd / && sha256sum -c "$check/graphics.sha256")
while read -r path target; do
    [ "$(readlink "$path")" = "$target" ]
done < "$check/graphics-links.txt"
systemctl is-active marble-droidmedia-codec.socket marble-camera-hal.socket
systemctl is-active usb-moded.service
[ "$(systemctl show policies-setup.service -p Result --value)" = success ]
echo 'marble_guest_usb_policy=pass|udc=dummy_udc.0'
systemctl show marble-cpu-governor.service -p ActiveState -p Result -p ConditionResult --no-pager
[ "$(systemctl show marble-cpu-governor.service -p Result --value)" = success ]
modinfo ir_spi | grep '^filename:'
for factory in droidvdec droidadec marblecamsrc; do
    echo "marble_gst_factory=$factory"
    gst-inspect-1.0 "$factory" > "/run/marble-$factory.inspect"
    sed -n '1,11p' "/run/marble-$factory.inspect"
done
# Start the normal user manager on hardwareless QEMU and register launch
# consent for the test desktop entry using the production Sailjail D-Bus API.
install -d -o 100000 -g 100000 /run/user/100000 /run/user/100000/dbus
systemctl start user@100000.service
as_user() {
    /usr/local/libexec/run-as-sailfish /usr/bin/env         HOME=/home/defaultuser USER=defaultuser XDG_RUNTIME_DIR=/run/user/100000         DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/100000/dbus/user_bus_socket "$@"
}
as_user systemctl --user start dbus.socket
as_user systemctl --user show-environment > /run/marble-qemu-user-environment
grep -Fx 'QSG_RENDER_LOOP=threaded' /run/marble-qemu-user-environment
grep -Fx 'QT_QPA_GENERIC_PLUGINS=marblecoveralpha' /run/marble-qemu-user-environment
systemctl start sailjaild
gdbus call --system --dest org.sailfishos.sailjaild1 --object-path /org/sailfishos/sailjaild1     --method org.sailfishos.sailjaild1.SetLaunchAllowed 100000 marble-qemu-sandbox 1
as_user sailjail -v -p marble-qemu-sandbox -- /usr/bin/marble-qemu-sandbox
systemctl --failed --no-legend --no-pager > /run/marble-qemu-unit-failures
cat /run/marble-qemu-unit-failures
failed=$(awk '{print $1}' /run/marble-qemu-unit-failures)
for unit in $failed; do
    case "$unit" in
        systemd-modules-load.service)
            # Only lack of a physical PMIC/MTD in this fixture is expected.
            journalctl -b -u "$unit" --no-pager -o cat > /run/marble-qemu-kmod-log
            grep -E 'Failed to insert' /run/marble-qemu-kmod-log > /run/marble-qemu-kmod-errors
            if grep -vE "Failed to insert '(pm8941_pwrkey|mtdoops)': (No such device|Invalid argument)" /run/marble-qemu-kmod-errors; then
                exit 1
            fi
            echo "marble_qemu_hardware_absent=$unit"
            cat /run/marble-qemu-kmod-errors ;;
        *) echo "marble_qemu_unexpected_failure=$unit"; exit 1 ;;
    esac
done
for name in marble-fp-hal.service marble-bt-hal.service marble-slpi.service marble-efs-shadow.service; do
    printf 'hardware-qualified %s\n' "$name"
    systemctl show "$name" -p ActiveState -p Result -p ConditionResult --no-pager
done
echo MARBLE_RPMS_ROOTFS_QEMU_PASS
