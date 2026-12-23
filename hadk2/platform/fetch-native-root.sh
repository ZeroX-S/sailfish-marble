#!/android/marble-initrd/busybox sh
set -eu

bb() { /android/marble-initrd/busybox "$@"; }
target=/marble-full
download=/marble-download
status=/marble-net/www/status
mode=${1:-switch-root}

fail()
{
    printf '<4>marble_native_full|phase=failed|reason=%s\n' "$1" >/dev/kmsg || :
    bb sleep 4
    bb reboot -f
    exit 1
}

[ -f "$status" ] || fail network-unavailable
IFS= read -r run_id < /android/marble-initrd/usb-probe-id
IFS= read -r checksum < /android/marble-initrd/native-root.sha256
IFS= read -r expected_release < /android/marble-initrd/native-root.version
bb mkdir -p "$target" "$download"
bb mount -t tmpfs -o mode=0755,size=1800m tmpfs "$target" || fail root-tmpfs
bb mount -t tmpfs -o mode=0700,size=600m tmpfs "$download" || fail download-tmpfs

url="http://192.168.231.2:18081/$run_id/rootfs.tar.gz"
archive="$download/rootfs.tar.gz"
for _ in 1 2 3 4 5 6; do
    if bb timeout 165 /android/marble-initrd/busybox wget -q -T 10 -O "$archive" "$url"; then break; fi
    bb rm -f "$archive"
    bb sleep 2
done
[ -s "$archive" ] || fail download
printf '%s  %s\n' "$checksum" "$archive" | bb sha256sum -c || fail checksum
bb tar -xzf "$archive" -C "$target" || fail unpack
bb chmod 0755 "$target" || fail root-traversal
bb chmod 0755 "$target/home" || fail home-traversal
bb chmod 0644 "$target/etc/passwd" "$target/etc/group" || fail account-database
test -f "$target/etc/sailfish-release" || fail missing-release
bb grep -Fqx 'ID=sailfishos' "$target/etc/sailfish-release" || fail wrong-release-id
bb grep -Fqx "VERSION_ID=$expected_release" "$target/etc/sailfish-release" || fail wrong-release-version
test -x "$target/usr/lib/systemd/systemd" || fail missing-systemd
test -x "$target/usr/local/libexec/marble-sailfish-session" || fail missing-session
bb rm -f "$archive"
bb umount "$download"

bb mkdir -p "$target/etc/systemd/system" "$target/usr/local/libexec/marble-netboot"
bb cp /android/marble-initrd/busybox "$target/usr/local/libexec/marble-netboot/busybox"
bb cp /android/marble-initrd/native-full-session "$target/usr/local/libexec/marble-native-full-session"
bb cp /android/marble-initrd/native-identity "$target/usr/local/libexec/marble-native-identity"
bb cp /android/marble-initrd/native-sailfish-session "$target/usr/local/libexec/marble-sailfish-session"
bb chmod 0755 "$target/usr/local/libexec/marble-netboot/busybox" \
    "$target/usr/local/libexec/marble-native-full-session" \
    "$target/usr/local/libexec/marble-native-identity" \
    "$target/usr/local/libexec/marble-sailfish-session"
if [ -r /android/marble-initrd/display-modules/modules.load ]; then
    bb mkdir -p "$target/usr/local/lib"
    bb cp -a /android/marble-initrd/display-modules "$target/usr/local/lib/marble-display-modules"
    bb cp /android/marble-initrd/probe-native-drm "$target/usr/local/libexec/probe-native-drm"
    bb cp /android/marble-initrd/native-display-session "$target/usr/local/libexec/marble-native-display-session"
    bb chmod 0755 "$target/usr/local/libexec/probe-native-drm" \
        "$target/usr/local/libexec/marble-native-display-session"
fi
# This initrd uses BusyBox tar. Extract each private overlay with -o
# into an empty directory, then move only its expected top-level tree.
unpack_private_overlay()
(
    stage=$(bb mktemp -d "$target/.marble-overlay.XXXXXXXX") || exit 1
    trap 'bb rm -rf "$stage"' EXIT
    bb tar -xozf "$1" -C "$stage" || exit 1
    [ -d "$stage/$2" ] && [ ! -L "$stage/$2" ] &&
        [ ! -e "$target/$2" ] && [ ! -L "$target/$2" ] || exit 1
    bb mv -T "$stage/$2" "$target/$2"
)
if [ -r /android/marble-initrd/native-weston.tar.gz ]; then
    unpack_private_overlay /android/marble-initrd/native-weston.tar.gz marble-native-weston || fail weston-unpack
    if [ -d "$target/marble-native-weston/share/libinput" ]; then
        bb cp -a "$target/marble-native-weston/share/libinput" "$target/usr/share/"
    fi
    bb cp /android/marble-initrd/native-compositor "$target/usr/local/libexec/marble-native-compositor"
    bb chmod 0755 "$target/usr/local/libexec/marble-native-compositor"
    if [ -x /android/marble-initrd/display-strace ]; then
        bb cp /android/marble-initrd/display-strace "$target/usr/local/libexec/marble-display-strace"
        bb chmod 0755 "$target/usr/local/libexec/marble-display-strace"
    fi
    if [ -x /android/marble-initrd/probe-native-touch ]; then
        bb cp /android/marble-initrd/probe-native-touch "$target/usr/local/libexec/probe-native-touch"
        bb chmod 0755 "$target/usr/local/libexec/probe-native-touch"
    fi
    if [ -x /android/marble-initrd/native-lipstick ]; then
        bb cp /android/marble-initrd/native-lipstick "$target/usr/local/libexec/marble-native-lipstick"
        bb chmod 0755 "$target/usr/local/libexec/marble-native-lipstick"
    fi
fi
if [ -r /android/marble-initrd/native-graphics.tar.gz ]; then
    unpack_private_overlay /android/marble-initrd/native-graphics.tar.gz marble-gfx || fail graphics-unpack
fi
if [ -r /android/marble-initrd/native-gpu.tar.gz ]; then
    unpack_private_overlay /android/marble-initrd/native-gpu.tar.gz marble-gpu || fail gpu-unpack
    bb cp /android/marble-initrd/native-gpu-probe "$target/usr/local/libexec/marble-native-gpu-probe"
    bb chmod 0755 "$target/usr/local/libexec/marble-native-gpu-probe"
fi
if [ -r /android/marble-initrd/native-debug.tar.gz ]; then
    unpack_private_overlay /android/marble-initrd/native-debug.tar.gz marble-debug || fail debug-unpack
    bb cp /android/marble-initrd/native-ssh "$target/usr/local/libexec/marble-native-ssh"
    bb chmod 0755 "$target/usr/local/libexec/marble-native-ssh"
    bb cat > "$target/etc/systemd/system/marble-native-ssh.service" <<'UNIT'
[Unit]
Description=Redmi Sailfish RAM USB debug shell
DefaultDependencies=no
ConditionPathExists=/marble-net/session-kept

[Service]
ExecStart=/bin/sh -c 'exec /usr/local/libexec/marble-native-ssh >>/marble-net/www/ssh.log 2>&1'
Restart=on-failure
RestartSec=2s
UNIT
fi
if [ -x /android/marble-initrd/native-hal-storage ]; then
    bb cp /android/marble-initrd/native-hal-storage "$target/usr/local/libexec/marble-native-hal-storage"
    bb chmod 0755 "$target/usr/local/libexec/marble-native-hal-storage"
fi
printf '%s\n' "$run_id" > "$target/etc/marble-native-run-id"
printf '%s\n' "$expected_release" > "$target/etc/marble-native-runtime-version"
if [ -f /android/marble-initrd/resident ]; then
    : > "$target/etc/marble-native-resident"
fi
bb cat > "$target/etc/systemd/system/marble-native-full.target" <<'UNIT'
[Unit]
Description=Redmi Sailfish RAM userspace
DefaultDependencies=no
Requires=marble-native-full.service
After=marble-native-full.service
UNIT
bb cat > "$target/etc/systemd/system/marble-native-full.service" <<'UNIT'
[Unit]
Description=Start the Sailfish session and verify the native boot
DefaultDependencies=no
OnFailure=marble-native-recover.service

[Service]
Type=simple
ExecStart=/bin/sh -c 'exec /bin/sh /usr/local/libexec/marble-native-full-session >/dev/kmsg 2>&1'
UNIT
bb cat > "$target/etc/systemd/system/marble-native-recover.service" <<'UNIT'
[Unit]
Description=Return from an unsuccessful Redmi RAM boot
DefaultDependencies=no
ConditionPathExists=!/marble-net/session-kept

[Service]
Type=oneshot
ExecStart=/bin/sh -c '/usr/local/libexec/marble-netboot/busybox sleep 10; exec /usr/local/libexec/marble-netboot/busybox reboot -f'
UNIT
bb ln -sfn marble-native-full.target "$target/etc/systemd/system/default.target"

if [ "$mode" = direct ]; then
    [ "$$" -eq 1 ] || fail expected-pid1
    for entry in proc sys dev config marble-net; do
        bb mkdir -p "$target/$entry"
        bb mount -o rbind "/$entry" "$target/$entry" || fail "mount-$entry"
    done
    printf '<5>marble_native_full|phase=exec-systemd|id=%s\n' "$run_id" >/dev/kmsg
    exec /android/marble-initrd/busybox chroot "$target" /usr/lib/systemd/systemd
fi

printf '<5>marble_native_full|phase=switch-root|id=%s\n' "$run_id" >/dev/kmsg
if ! /usr/bin/systemctl --no-block switch-root "$target" /usr/lib/systemd/systemd \
    > /marble-net/switch-root.log 2>&1; then
    while IFS= read -r line; do
        printf '<4>marble_native_full|switch_root_error=%s\n' "$line" >/dev/kmsg
    done < /marble-net/switch-root.log
    fail switch-root
fi
