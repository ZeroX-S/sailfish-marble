#!/usr/bin/env bash
set -euo pipefail
umask 022

platform=$(cd "$(dirname "$0")" && pwd)
sdk=$(realpath "$1")
output=$(realpath -m "$2")
[[ $(uname -m) == aarch64 ]]
expected_release=${MARBLE_SAILFISH_RUNTIME_VERSION:-5.3.0.22}
[[ "$expected_release" =~ ^[0-9]+(\.[0-9]+){3}$ ]]
grep -Fx 'ID=sailfishos' "$sdk/etc/sailfish-release"
grep -Fx "VERSION_ID=$expected_release" "$sdk/etc/sailfish-release"
mkdir "$output"
root="$output/root"
mkdir -p "$root"/{dev,proc,sys,run,etc,root,home/defaultuser,tmp,var,usr/local/libexec}
ln -s ../run "$root/var/run"
case "${MARBLE_NATIVE_BASE_ONLY:-0}" in
    0) ;;
    1) : > "$root/etc/marble-native-base-only" ;;
    *) exit 2 ;;
esac
chmod 0755 "$root" "$root/home"
chmod 1777 "$root/tmp"
chmod 0700 "$root/root" "$root/home/defaultuser"
chown 100000:100000 "$root/home/defaultuser"

rsync -a --relative --exclude='*.a' --exclude='*.la' --exclude='/usr/include/***' \
    --exclude='/usr/src/***' --exclude='/usr/share/doc/***' --exclude='/usr/share/man/***' \
    --exclude='/usr/lib/gcc/***' --exclude='/usr/lib/debug/***' --exclude='/usr/lib64/debug/***' \
    "$sdk/./bin" "$sdk/./sbin" "$sdk/./lib" "$sdk/./lib64" "$sdk/./usr" \
    "$sdk/./etc/sailfish-release" "$sdk/./etc/os-release" "$sdk/./etc/fonts" \
    "$sdk/./etc/xdg" "$sdk/./etc/dconf" "$sdk/./etc/ld.so.conf" "$sdk/./etc/ld.so.conf.d" "$root/"
if [[ -n ${MARBLE_DIRECT_QT_KMS_DIR:-} ]]; then
    direct_qt=$(realpath "$MARBLE_DIRECT_QT_KMS_DIR")
    test -r "$direct_qt/kms.json"
    test -r "$direct_qt/plugins/platforms/libqeglfs.so"
    test -r "$direct_qt/plugins/egldeviceintegrations/libqeglfs-kms-integration.so"
    cp -a "$direct_qt" "$root/marble-direct-qt"
    install -Dm 0644 "$platform/../graphics/99-marble-direct-graphics.rules" "$root/etc/udev/rules.d/99-marble-direct-graphics.rules"
fi
if [[ -n ${MARBLE_NATIVE_POWER_MODULES_DIR:-} ]]; then
    native_power=$(realpath "$MARBLE_NATIVE_POWER_MODULES_DIR")
    (cd "$native_power" && sha256sum -c SHA256SUMS)
    mkdir "$root/marble-native-power"
    install -m 0644 "$native_power"/{kernel.release,SHA256SUMS,*.ko} "$root/marble-native-power/"
    install -m 0755 "$platform/netboot-native-power.sh" "$root/usr/local/libexec/marble-native-power"
fi
if [[ -n ${MARBLE_NATIVE_WLAN_DIR:-} ]]; then
    wlan=$(realpath "$MARBLE_NATIVE_WLAN_DIR")
    (cd "$wlan" && sha256sum -c SHA256SUMS)
    cp -a "$wlan" "$root/marble-native-wlan"
    install -m 0755 "$platform/netboot-native-wlan.sh" "$root/usr/local/libexec/marble-native-wlan"
fi
if [[ -n ${MARBLE_NATIVE_BATTERY_DIR:-} ]]; then
    battery=$(realpath "$MARBLE_NATIVE_BATTERY_DIR")
    (cd "$battery" && sha256sum -c SHA256SUMS)
    cp -a "$battery" "$root/marble-native-battery"
    install -m 0755 "$platform/netboot-native-battery.sh" "$root/usr/local/libexec/marble-native-battery"
fi
if [[ -n ${MARBLE_NATIVE_AUDIO_DIR:-} ]]; then
    test -x "$root/usr/local/libexec/marble-native-battery"
    audio=$(realpath "$MARBLE_NATIVE_AUDIO_DIR")
    (cd "$audio" && sha256sum -c SHA256SUMS)
    cp -a "$audio" "$root/marble-native-audio"
    install -m 0755 "$platform/../peripherals/audio/netboot-native-audio.sh" "$root/usr/local/libexec/marble-native-audio"
fi
if [[ -n ${MARBLE_NATIVE_PD_MAPPER_DIR:-} ]]; then
    test -x "$root/usr/local/libexec/marble-native-audio"
    mapper=$(realpath "$MARBLE_NATIVE_PD_MAPPER_DIR")
    (cd "$mapper" && sha256sum -c SHA256SUMS)
    cp -a "$mapper" "$root/marble-native-pd-mapper"
fi
if [[ -n ${MARBLE_NATIVE_HAPTICS_DIR:-} ]]; then
    haptics=$(realpath "$MARBLE_NATIVE_HAPTICS_DIR")
    (cd "$haptics" && sha256sum -c SHA256SUMS)
    cp -a "$haptics" "$root/marble-native-haptics"
    cp -a "$sdk/etc/profiled" "$root/etc/"
    install -m 0644 "$platform/../peripherals/haptics/marble-haptics-profile.ini" "$root/etc/profiled/90.marble-haptics.ini"
    install -m 0644 "$platform/../peripherals/haptics/marble-ffmemless.ini" "$root/etc/marble-ffmemless.ini"
    install -D -m 0644 "$platform/../peripherals/haptics/99-marble-haptics.rules" "$root/etc/udev/rules.d/99-marble-haptics.rules"
    install -m 0755 "$platform/../peripherals/haptics/netboot-native-haptics.sh" "$root/usr/local/libexec/marble-native-haptics"
fi
if [[ -n ${MARBLE_NATIVE_NFC_DIR:-} ]]; then
    nfc=$(realpath "$MARBLE_NATIVE_NFC_DIR")
    (cd "$nfc" && sha256sum -c SHA256SUMS)
    rsync -a --exclude='/lib/systemd/system/***' "$nfc/root/usr/" "$root/usr/"
    rsync -a "$nfc/root/etc/" "$root/etc/"
    install -d "$root/marble-native-nfc"
    cp -a "$nfc/modules" "$root/marble-native-nfc/"
    install -m 0644 "$nfc/"{modules.SHA256SUMS,modules.load,kernel.release} "$root/marble-native-nfc/"
    install -m 0755 "$nfc/probe-native-nfc" "$root/marble-native-nfc/"
    install -Dm 0644 "$platform/../peripherals/nfc/99-marble-nfc.rules" "$root/etc/udev/rules.d/99-marble-nfc.rules"
    install -Dm 0644 "$platform/../peripherals/nfc/marble-native-nfc.service" "$root/etc/systemd/system/marble-native-nfc.service"
    install -m 0755 "$platform/../peripherals/nfc/netboot-native-nfc.sh" "$root/usr/local/libexec/marble-native-nfc"
fi
if [[ -n ${MARBLE_NATIVE_SLPI_DIR:-} || -n ${MARBLE_NATIVE_SSC_DIR:-} ]]; then
    bash "$platform/../peripherals/sensors/install-native-sensors.sh" \
        "${MARBLE_NATIVE_SLPI_DIR:?pair the SLPI firmware bundle with SSC}" \
        "${MARBLE_NATIVE_SSC_DIR:?pair the SSC runtime bundle with SLPI}" "$root"
fi
cat > "$root/etc/passwd" <<'EOF'
root:x:0:0:root:/root:/bin/sh
messagebus:x:82:82:Private system bus:/:/sbin/nologin
defaultuser:x:100000:100000:Sailfish user:/home/defaultuser:/bin/sh
EOF
cat > "$root/etc/group" <<'EOF'
root:x:0:
messagebus:x:82:
defaultuser:x:100000:
EOF
chmod 0644 "$root/etc/passwd" "$root/etc/group"
if [[ -d "$root/marble-native-nfc" ]]; then
    useradd --root "$root" --system --user-group --home-dir /var/lib/nfcd --shell /sbin/nologin nfc
fi
if [[ -x "$root/sbin/ldconfig" ]]; then
    chroot "$root" /sbin/ldconfig
fi
install -D -m 0644 "$platform/../graphics/silica-screen.txt" "$root/etc/dconf/db/vendor.d/90-marble-screen"
chroot "$root" /usr/bin/dconf update
chmod 0644 "$root/etc/dconf/db/vendor"
install -m 0755 "$platform/live-sailfish-session.sh" "$root/usr/local/libexec/marble-sailfish-session"
install -Dm 0644 "$platform/marble-native-system-bus.conf" "$root/etc/dbus-1/system.d/90-marble-native.conf"
cc -O2 -Wall -Wextra -Werror -static -s "$platform/run-as-sailfish.c" \
    -o "$root/usr/local/libexec/run-as-sailfish"
cc -O2 -Wall -Wextra -Werror -static -s "$platform/marble-rename-exchange.c" \
    -o "$root/usr/local/libexec/marble-rename-exchange"
cc -O2 -Wall -Wextra -Werror -static -s "$platform/../graphics/egl/egl-probe-mount.c" \
    -o "$output/mount-helper"
chroot "$sdk" rpm -qa --qf '%{NAME} %{VERSION}-%{RELEASE} %{ARCH}\n' | LC_ALL=C sort > "$output/packages.txt"
(
    cd "$root"
    tar -c --numeric-owner -f - . | gzip -1 > "$output/rootfs.tar.gz"
)
(
    cd "$output"
    sha256sum rootfs.tar.gz packages.txt mount-helper > SHA256SUMS
    cat SHA256SUMS
)
