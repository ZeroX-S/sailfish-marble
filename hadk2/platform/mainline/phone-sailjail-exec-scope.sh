#!/bin/sh
# Run a verified stock application in a private RAM launch scope.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
umask 077

fail()
{
    printf 'marble_sailjail_scope=blocked|reason=%s\n' "$1" >&2
    exit 1
}

egl_source=
outer_ns=
application=jolla-calculator
case "$#:${1:-}" in
    1:*) expected_boot=$1 ;;
    3:--native-egl)
        expected_boot=$2
        egl_source=$3
        [ -n "$egl_source" ] || fail missing-native-egl
        ;;
    3:--native-camera)
        expected_boot=$2
        egl_source=$3
        application=jolla-camera
        [ -n "$egl_source" ] || fail missing-native-egl
        ;;
    5:--inside) expected_boot=$2; outer_ns=$3; egl_source=$4; application=$5 ;;
    *)
        printf 'Usage: %s VERIFIED_RAM_BOOT_ID | {--native-egl | --native-camera} VERIFIED_RAM_BOOT_ID RENDERER_LIB_DIR\n' "$0" >&2
        exit 2
        ;;
esac
case "$application" in jolla-calculator|jolla-camera) ;; *) fail unexpected-application ;; esac
[ "$(id -u)" = 0 ] && [ "$(uname -m):$(uname -r)" = aarch64:7.2.8 ] || fail expected-mainline-ram
[ "$(cat /proc/sys/kernel/random/boot_id)" = "$expected_boot" ] || fail boot-id-mismatch
if ! grep -Fxq ID=sailfishos /etc/sailfish-release ||
    ! grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release; then
    fail unexpected-release
fi
[ -f /run/marble-halium-dedicated-kernel ] && [ -r /marble-net/mainline-identity ] || fail expected-mainline-ram
read -r run_id profile board < /marble-net/mainline-identity
[ "$profile:$board" = physical:marble ] || fail unexpected-board
tr '\000' '\n' < /sys/firmware/devicetree/base/compatible | grep -Fxq xiaomi,marble || fail unexpected-board
for path in / /usr /home /run; do
    [ "$(findmnt -nr -o FSTYPE --target "$path")" = tmpfs ] || fail expected-tmpfs
done
root_is_nosuid()
{
    findmnt -nr -o OPTIONS --target / | grep -Eq '(^|,)nosuid(,|$)'
}
root_is_nosuid || fail expected-nosuid-root
[ "$(awk '$1 == "NoNewPrivs:" {print $2}' /proc/self/status)" = 0 ] || fail inherited-no-new-privs
for kind in pid user; do
    [ "$(readlink "/proc/self/ns/$kind")" = "$(readlink "/proc/1/ns/$kind")" ] || fail expected-host-launch-context
done

firejail=/usr/bin/firejail
sailjail=/usr/bin/sailjail
app=/usr/bin/$application
desktop=/usr/share/applications/$application.desktop
profile_file=/etc/sailjail/permissions/Base.permission
firejail_config=/etc/firejail/firejail.config
for path in "$firejail" "$sailjail" "$app" "$desktop" "$profile_file" "$firejail_config"; do
    [ -f "$path" ] && [ ! -L "$path" ] || fail expected-stock-file
done
[ "$(rpm -q firejail)" = firejail-0.9.78+git1-1.11.5.jolla.aarch64 ] &&
    [ "$(rpm -q sailjail)" = sailjail-1.2.0-1.20.2.jolla.aarch64 ] || fail unexpected-stock-packages
[ "$(stat -c '%a %U %G' "$firejail")" = '4755 root root' ] &&
    [ "$(stat -c '%a %U %G' "$sailjail")" = '2755 root privileged' ] || fail unexpected-stock-ownership
sha256sum -c >/dev/null <<EOF || fail unexpected-stock-hash
afa0b55d2016dc9187bd99cd2c1ad2267dae9bc2059c7e3a6be01395b5676971  $firejail
afb3284ad773505e51484c5761541f0927ab619603d173c339a25b1437ad138a  $sailjail
06f4922210a7dd9a139575c22559a98af5740d42693f374eb4da32545ee1415b  $profile_file
fea157db16b4b1579593e846457e6376bd6abac0bf82b581f0c8cd0015f38b96  $firejail_config
EOF
if [ "$application" = jolla-camera ]; then
    [ "$(rpm -q jolla-camera)" = jolla-camera-1.3.19-1.13.1.jolla.aarch64 ] || fail unexpected-camera-package
    sha256sum -c >/dev/null <<EOF || fail unexpected-camera-hash
4e53a67e4a17c836f753157b4bd7eb1e129c4057cde50951091b61411cbf52bd  $app
2f7c40c67895973da0c214f66d4ae0bd4dac56bb32b5e3be5047209619632dce  $desktop
df6b22a3b9f0aead1756e8c17db1a340ad56495b6ee823927531934dc43fb43e  /etc/sailjail/permissions/Camera.permission
EOF
else
    sha256sum -c >/dev/null <<EOF || fail unexpected-calculator-hash
631dc0b2af6b1c5617fa7de158d0c283eaa8066343eae62ab6e23705d62bb28e  $app
caeb387df3a052b0bd948137ee377f767fb8b6f76b7766fa3f709f4d035f1148  $desktop
EOF
fi

runtime=/run/user/100000
[ "$(id -u defaultuser)" = 100000 ] && [ "$(stat -c %u "$runtime")" = 100000 ] || fail unexpected-sailfish-user
[ -S "$runtime/dbus/user_bus_socket" ] || fail canonical-user-bus-unavailable
# Base.permission replaces /run/user/$UID inside the sandbox. Sailfish
# therefore publishes the compositor on the separate stock display path.
[ -S /run/display/wayland-0 ] && [ ! -L /run/display/wayland-0 ] || fail stock-wayland-socket-unavailable
for executable in /proc/[0-9]*/exe; do
    if [ "$(readlink "$executable" 2>/dev/null || :)" = "$app" ]; then
        fail application-already-running
    fi
done

here=$(dirname "$(readlink -f "$0")")
namespace=$(readlink /proc/self/ns/mnt)
if [ -z "$outer_ns" ]; then
    if [ "$application" = jolla-calculator ]; then
        sh "$here/phone-sailjail-check.sh" || fail desktop-permission-preflight
    fi
    exec unshare --mount --propagation private -- /bin/sh "$here/phone-sailjail-exec-scope.sh" \
        --inside "$expected_boot" "$namespace" "$egl_source" "$application"
fi
[ "$namespace" != "$outer_ns" ] && [ "$namespace" != "$(readlink /proc/1/ns/mnt)" ] || fail expected-private-mount-namespace

busybox=/marble-net/.watchdog/busybox
[ -x "$busybox" ] || fail bounded-launch-tool-missing
vault=$(mktemp -d /run/marble-sailjail-exec.XXXXXX)
vault_mounted=0
firejail_mounted=0
sailjail_mounted=0
egl_stage=
egl_mounted=0
cleanup()
{
    status=$?
    trap - EXIT
    if [ "$egl_mounted" = 1 ]; then
        # A dynamically linked umount would itself map libraries here.
        if "$busybox" umount /usr/lib64; then egl_mounted=0; else status=1; fi
    fi
    if [ -n "$egl_stage" ] && [ "$egl_mounted" = 0 ]; then rm -rf -- "$egl_stage" || status=1; fi
    if [ "$sailjail_mounted" = 1 ] && ! umount "$sailjail"; then status=1; fi
    if [ "$firejail_mounted" = 1 ] && ! umount "$firejail"; then status=1; fi
    if [ "$vault_mounted" = 1 ] && ! umount "$vault"; then status=1; fi
    rmdir "$vault" || status=1
    exit "$status"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mount -t tmpfs -o size=2048k,mode=0700,suid,nodev tmpfs "$vault"
vault_mounted=1
cp "$firejail" "$vault/firejail"
cp "$sailjail" "$vault/sailjail"
chown root:root "$vault/firejail"
chown root:privileged "$vault/sailjail"
chmod 4755 "$vault/firejail"
chmod 2755 "$vault/sailjail"
cmp -s "$firejail" "$vault/firejail" || fail stock-copy-mismatch
cmp -s "$sailjail" "$vault/sailjail" || fail stock-copy-mismatch
mount -o remount,ro,suid,nodev "$vault"
mount --bind "$vault/firejail" "$firejail"
firejail_mounted=1
mount --bind "$vault/sailjail" "$sailjail"
sailjail_mounted=1
umount "$vault"
vault_mounted=0
root_is_nosuid || fail expected-nosuid-root
for path in "$firejail" "$sailjail"; do
    options=$(findmnt -nr -o OPTIONS --target "$path")
    printf '%s\n' "$options" | grep -Eq '(^|,)ro(,|$)' || fail expected-read-only-executable
    printf '%s\n' "$options" | grep -Eq '(^|,)nodev(,|$)' || fail expected-nodev-executable
done
sh "$here/phone-sailjail-check.sh" --exec-policy || fail scoped-executable-policy
if [ "$application" = jolla-camera ]; then
    # Camera's stock profile also requires the packaged Sailjail group for a dry run.
    sh "$here/phone-sailjail-check.sh" --camera || fail desktop-permission-preflight
fi

seconds=20
set -- "$sailjail" --verbose --output=stdout -p "$application.desktop" "$app"
if [ "$application" = jolla-camera ]; then
    seconds=65
    set -- QT_GSTREAMER_CAMERABIN_SRC=marblecamerabin QT_GSTREAMER_CAMERABIN_VIDEOSRC=marblecamsrc \
        QT_LOGGING_RULES=org.sailfishos.multimedia.marblevideo.info=true \
        CAMERA_STARTUP_LOG=1 GST_DEBUG_NO_COLOR=1 GST_DEBUG=2,marblecamera:5,camerabin:4 "$@"
fi
if [ -n "$egl_source" ]; then
    egl_source=$(readlink -f "$egl_source") || fail missing-native-egl
    case "$egl_source" in /run/*) ;; *) fail expected-ram-egl-directory ;; esac
    [ -d "$egl_source" ] || fail missing-native-egl
    egl_stage=$(mktemp -d /run/marble-sailjail-egl.XXXXXX)
    install -d -m 0755 "$egl_stage/lib"
    for library in libEGL.so.1.0.0 libGLESv2.so.2.0.0 libgbm.so.1.0.0 libgallium-26.1.0.so; do
        [ -f "$egl_source/$library" ] && [ ! -L "$egl_source/$library" ] || fail missing-native-egl-library
        install -m 0644 "$egl_source/$library" "$egl_stage/lib/$library"
    done
    (
        cd "$egl_stage/lib"
        sha256sum -c <<'EOF'
5f2340649e6f199c113030a889329fccfd7ca28c6a5bf3e2fd9666fc085b2644  libEGL.so.1.0.0
9bba129e5c791f718c60b2e4a9ab337ad08a9ef5d97a86c05cbc64c73590b8c5  libGLESv2.so.2.0.0
66c917f41076470330446c3895cab8675c3d2430fb1c0699011e3a266d964814  libgbm.so.1.0.0
a2ca50b50fe335fc4bb09983428f4f0b24051f2af5fd8a1eda3884ec0c24f9bf  libgallium-26.1.0.so
EOF
    ) || fail unexpected-native-egl-hash

    # Firejail uses a private /etc. Keep its normal soname paths available
    # through a read-only overlay inside this launch namespace.
    mount -t overlay -o "ro,nosuid,nodev,lowerdir=$egl_stage/lib:/usr/lib64" overlay /usr/lib64
    egl_mounted=1
    if ! cmp -s /usr/lib64/libEGL.so.1 "$egl_stage/lib/libEGL.so.1.0.0" ||
        ! cmp -s /usr/lib64/libGLESv2.so.2 "$egl_stage/lib/libGLESv2.so.2.0.0" ||
        ! cmp -s /usr/lib64/libgbm.so.1 "$egl_stage/lib/libgbm.so.1.0.0"; then
        fail native-egl-soname-layout
    fi
    printf 'marble_sailjail_native_egl=ready|provider=mesa-26.1.0|scope=private-read-only-namespace\n'
    set -- QT_WAYLAND_CLIENT_BUFFER_INTEGRATION=wayland-egl QT_WAYLAND_DISABLE_WINDOWDECORATION=1 \
        LIBGL_ALWAYS_SOFTWARE=1 GALLIUM_DRIVER=softpipe QSG_INFO=1 WAYLAND_DEBUG=client "$@"
fi

# Firejail checks relative profile includes as the desktop user. Use the
# searchable RAM root so neither /root nor a user-writable directory is used.
[ "$(stat -c '%u:%a' /)" = 0:755 ] || fail unexpected-root-directory-mode
cd /
printf 'marble_sailjail_scope=launching|app=%s|id=%s|boot_id=%s|seconds=%s\n' \
    "$application" "$run_id" "$expected_boot" "$seconds"
"$busybox" timeout -k 3 "$seconds" runuser -u defaultuser -- env -i PATH="$PATH" LC_ALL=C \
    HOME=/home/defaultuser USER=defaultuser LOGNAME=defaultuser XDG_RUNTIME_DIR="$runtime" \
    DBUS_SYSTEM_BUS_ADDRESS=unix:path=/run/dbus/system_bus_socket \
    DBUS_SESSION_BUS_ADDRESS="unix:path=$runtime/dbus/user_bus_socket" \
    QT_QPA_PLATFORM=wayland WAYLAND_DISPLAY=../../display/wayland-0 \
    "$@"
