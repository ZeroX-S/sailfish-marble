#!/bin/sh
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
trap 'journalctl --no-pager -u sailjaild -u user@100000 -u "marble-fixture@*.service" -n 40 || :; systemctl --force poweroff' EXIT

as_user() {
    /usr/local/libexec/run-as-sailfish /usr/bin/env HOME=/home/defaultuser USER=defaultuser \
        XDG_RUNTIME_DIR=/run/user/100000 \
        DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/100000/dbus/user_bus_socket "$@"
}

check_graphics() {
    sha256sum -cs /worker9a/graphics.sha256
    while IFS=' ' read -r path expected; do
        [ "$(readlink "$path")" = "$expected" ] || return 1
    done < /worker9a/graphics-links.txt
}

cat /etc/os-release
uname -r
/usr/bin/worker9a-avcodec-inventory
check_graphics
printf 'graphics_baseline=passed\n'
rpm -V sailjail sailjail-permissions firejail
systemctl start marble-droidmedia-ipc-audit.socket
systemctl is-active marble-droidmedia-ipc-audit.socket

# Use the regular local UID, PAM login, user bus and Sailjail permission daemon.
install -d -o 100000 -g 100000 /run/user/100000 /run/user/100000/dbus
mkdir -p /run/systemd/boot-status
printf 'BOOTSTATE=USER\nSESSION_TARGET=basic.target\n' > /run/systemd/boot-status/bootstate
systemctl start systemd-logind systemd-user-sessions
systemctl start --no-block marble-test-login.service
for attempt in 1 2 3 4 5 6 7 8 9 10; do
    loginctl list-sessions --no-legend | grep -q defaultuser && break
    sleep 1
done
loginctl list-sessions
as_user systemctl --user start dbus.socket
systemctl start sailjaild
permissions() {
    method=$1
    shift
    gdbus call --system --dest org.sailfishos.sailjaild1 \
        --object-path /org/sailfishos/sailjaild1 --method "org.sailfishos.sailjaild1.$method" "$@"
}
# Normal permission-manager grant for this one disposable desktop application.
permissions SetLaunchAllowed 100000 worker9a-ipc-audit 1
permissions GetGrantedPermissions 100000 worker9a-ipc-audit
as_user sailjail -v -p worker9a-ipc-audit -- /usr/bin/worker9a-ipc-audit
journalctl --no-pager -u 'marble-droidmedia-ipc-audit@*.service' | grep ipc_audit_server=passed
if [ -d /worker9a/lib/modules ]; then
    /usr/bin/worker9a-vidc-mock
    /worker9a/abi/abi-audit
    for module in videocc_waipio msm_video; do
        modprobe -d /worker9a --show-depends "$module"
        modprobe -d /worker9a "$module"
        grep "^$module " /proc/modules
    done
    test ! -e /dev/video32 && test ! -e /dev/video33
    printf 'fixture_module_load=passed|qualcomm_vpu=absent\n'
fi
if [ -f /worker9a/check-camera ]; then
    /bin/sh /opt/camera-viewfinder-v1/install-viewfinder.sh --install
    for element in marblecamsrc marblecamerabin; do
        gst-inspect-1.0 "$element" > "/tmp/$element.audit"
        sed -n '1,7p' "/tmp/$element.audit"
    done
    systemctl start marble-fixture.socket
    gst-launch-1.0 -q marblecamsrc device=0 num-buffers=3 ! filesink location=/tmp/worker9a-camera.nv12
    echo '0242a1f9e03f932d61892202b755ca6fac39d608b1d88762ec7f39a8f324df1f  /tmp/worker9a-camera.nv12' |
        sha256sum -c -
    systemctl stop marble-fixture.socket
    printf 'stock_camera_fixture=passed|frames=3|format=NV12\n'
fi
rpm -V sailjail sailjail-permissions firejail
check_graphics
printf 'graphics_after=passed\n'
printf 'worker9a_hvf_ipc_audit=passed\n'
