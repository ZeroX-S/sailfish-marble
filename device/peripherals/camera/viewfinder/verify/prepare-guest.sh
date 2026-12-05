#!/bin/sh
set -eu
cd /var/lib/marble-hadk/build-camera-viewfinder
install -m 755 verify/qemu-check.sh root/qemu-check
# The fixture boots with the app RPM database in its baseline state.
# Let the installer supply the real plugin, units and session environment.
rm -f root/usr/lib64/gstreamer-1.0/libgstmarblecamera.so root/var/lib/environment/nemo/80-marble-camera.conf
mkdir -p root/etc/systemd/system/marble-camera-hal.service.d
cat > root/etc/systemd/system/marble-camera-hal.service.d/10-qemu-fixture.conf <<'UNIT'
[Service]
ExecStart=
ExecStart=/usr/libexec/marble-camera-viewfinder-v2/camera/dispatch-camera /usr/libexec/marble-camera-viewfinder-v2/camera/check-camera-grant /fixture-session
UNIT
cat > root/etc/systemd/system/marble-check.service <<'UNIT'
[Unit]
DefaultDependencies=no
After=systemd-journald.service dbus.service
Requires=dbus.service
[Service]
Type=oneshot
ExecStart=/qemu-check
StandardOutput=tty
StandardError=tty
TTYPath=/dev/ttyAMA0
UNIT
# Use the installed multi-user.target.wants edge during the second boot.
# This target starts the check without starting unrelated phone units in the VM.
cat > root/etc/systemd/system/multi-user.target <<'UNIT'
[Unit]
Description=Camera HVF multi-user boot
DefaultDependencies=no
Wants=marble-check.service
UNIT
touch root/fixture-android/cold-start root/fixture-android/render-scene
cat > root/etc/systemd/system/marble-test-login.service <<'UNIT'
[Unit]
DefaultDependencies=no
After=systemd-logind.service
[Service]
User=100000
PAMName=autologin
TTYPath=/dev/ttyAMA0
Environment=XDG_SEAT=seat0 XDG_VTNR=0 XDG_SESSION_TYPE=wayland
ExecStart=/bin/sleep 280
UNIT
if [ ! -d root/marble-native-weston ]; then
    cp -a ../marble-proper-v1/work/headless/marble-native-weston root/
fi
sh verify/build-seat.sh
cc -static -O2 -Wall -Wextra -Werror verify/focus-fixture.c -o root/focus-fixture
cc -static -O2 -Wall -Wextra -Werror verify/denied-client.c -o root/usr/bin/marble-deny-client
install -m 755 verify/fixture-session.sh root/fixture-session
