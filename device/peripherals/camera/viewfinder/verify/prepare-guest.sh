#!/bin/sh
set -eu
cd /var/lib/marble-hadk/build-p10-camera-capture
install -m 755 verify/qemu-check.sh root/qemu-check
install -m 644 verify/zoom-controls.qml.inc root/qemu-zoom-controls.qml.inc
# The fixture boots with the app RPM database in its baseline state.
# Let the installer supply the real plugin, units and session environment.
rm -f root/usr/lib64/gstreamer-1.0/libgstmarblecamera.so root/var/lib/environment/nemo/80-marble-camera.conf
mkdir -p root/etc/systemd/system/marble-camera-hal.service.d
cat > root/etc/systemd/system/marble-camera-hal.service.d/10-qemu-fixture.conf <<'UNIT'
[Service]
ExecStart=
ExecStart=/fixture-dispatch
Environment=MARBLE_CAMERA_LED_ROOT=/fixture-leds
UNIT
# Keep every session marker during bursts of fixture camera switches.
mkdir -p root/etc/systemd/journald.conf.d
cat > root/etc/systemd/journald.conf.d/90-camera-fixture.conf <<'CONF'
[Journal]
RateLimitBurst=2000
RuntimeMaxUse=8M
CONF
cat > root/fixture-dispatch <<'SCRIPT'
#!/bin/sh
prefix=/usr/libexec/marble-camera-viewfinder-v2
if [ "$(readlink /etc/systemd/system/marble-camera-hal.service)" = /usr/libexec/marble-camera-capture-v3/integration/marble-camera-hal.service ]; then
    prefix=/usr/libexec/marble-camera-capture-v3
fi
exec "$prefix/camera/dispatch-camera" "$prefix/camera/check-camera-grant" /fixture-session
SCRIPT
chmod 755 root/fixture-dispatch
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
if [ -r root/opt/capture-codec-fixture/libavcodec.so.62 ]; then
    path=root/etc/systemd/system/marble-droidmedia-codec@.service.d
    mkdir -p "$path"
    printf '[Service]\nEnvironment=LD_LIBRARY_PATH=/opt/capture-codec-fixture\n' > "$path/10-hvf-encoder.conf"
fi
for led in led:switch_0 led:torch_0 led:torch_3 led:flash_0 led:flash_3; do
    mkdir -p "root/fixture-leds/$led"
    printf '0\n' > "root/fixture-leds/$led/brightness"
done
touch root/fixture-leds/led:switch_0/off_time root/fixture-leds/led:flash_0/flash_timeout \
    root/fixture-leds/led:flash_3/flash_timeout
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
ExecStart=/bin/sleep 400
UNIT
if [ ! -d root/marble-native-weston ]; then
    cp -a ../marble-proper-v1/work/headless/marble-native-weston root/
fi
tools=../build-droidmedia-v1/dev-inputs/ffmpeg-tools-8.1.2+git1-1.14.3.jolla.aarch64.rpm
chroot root /usr/bin/rpm2cpio < "$tools" | (cd root && cpio -idmu --quiet --no-absolute-filenames)
sh verify/build-seat.sh
cc -static -O2 -Wall -Wextra -Werror verify/focus-fixture.c -o root/focus-fixture
cc -static -O2 -Wall -Wextra -Werror verify/denied-client.c -o root/usr/bin/marble-deny-client
install -m 755 verify/fixture-session.sh root/fixture-session
