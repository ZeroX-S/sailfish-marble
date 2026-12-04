#!/usr/bin/env bash
set -euo pipefail

platform=$(cd "$(dirname "$0")" && pwd)
stock=$(realpath "${1:?verified stock boot.img}")
mkbootimg=$(realpath "${2:?mkbootimg.py}")
sdk=$(realpath "${3:?Sailfish aarch64 SDK root}")
output=$(realpath -m "${4:?new output directory}")
id=${5:?unique 16-character run ID}
mode=${6:-native}
kernel=${10:-}
[[ $(uname -m) == aarch64 && $id =~ ^[a-f0-9]{16}$ ]]
case "$mode" in
    native|native-usb|native-ecm) loader_flags=() ;;
    native-full|native-resident) loader_flags=(-DMARBLE_WATCHDOG_SECONDS=240) ;;
    preflight|preflight-usb|preflight-usb-ecm) loader_flags=(-DMARBLE_PREFLIGHT) ;;
    *) exit 2 ;;
esac
if [[ -n "$kernel" && "$mode" != native-full && "$mode" != native-resident ]]; then
    printf '%s\n' 'A matched kernel requires native-full or native-resident.' >&2
    exit 2
fi
printf '%s  %s\n' 6e723ec7f6ac71468d1e1de91e472e18cc8e2cd6699929b3b5e8f7c7163f06a2 "$stock" | sha256sum -c
grep -Fx 'ID=sailfishos' "$sdk/etc/sailfish-release"
sdk_version=$(sed -n 's/^VERSION_ID=//p' "$sdk/etc/sailfish-release")
runtime_version=${MARBLE_SAILFISH_RUNTIME_VERSION:-$sdk_version}
[[ "$sdk_version" =~ ^[0-9]+(\.[0-9]+){3}$ && "$runtime_version" =~ ^[0-9]+(\.[0-9]+){3}$ ]]
mkdir "$output"
stock_root="$output/stock-root"
mkdir "$stock_root"
python3 "$(dirname "$mkbootimg")/unpack_bootimg.py" --boot_img "$stock" --out "$output/stock"
(
    cd "$stock_root"
    lz4 -dc "$output/stock/ramdisk" | cpio -idm --quiet --no-absolute-filenames
)
test -x "$stock_root/init"
mkdir "$stock_root/marble-initrd" "$stock_root/marble-root"
mv "$stock_root/init" "$stock_root/init.android"
install -m 0755 /bin/busybox "$stock_root/marble-initrd/busybox"
if [[ "$mode" == preflight-usb || "$mode" == native-usb || "$mode" == preflight-usb-ecm || "$mode" == native-ecm || "$mode" == native-full || "$mode" == native-resident ]]; then
    usb_probe_root=$(realpath "${7:?rootfs from the stock USB probe build required}")
    test -s "$usb_probe_root/lib/modules/modules.dep"
    test -s "$usb_probe_root/probe-modules"
    cp -a "$usb_probe_root/lib/modules" "$stock_root/marble-initrd/usb-modules"
    install -m 0644 "$usb_probe_root/probe-modules" "$stock_root/marble-initrd/usb-modules.load"
    install -m 0755 "$platform/preflight-usb.sh" "$stock_root/marble-initrd/usb-witness"
    if [[ "$mode" == preflight-usb-ecm || "$mode" == native-ecm || "$mode" == native-full || "$mode" == native-resident ]]; then
        install -m 0755 "$platform/preflight-usb-ecm.sh" "$stock_root/marble-initrd/usb-ecm-witness"
    fi
    printf '%s\n' "$id" > "$stock_root/marble-initrd/usb-probe-id"
fi
if [[ "$mode" == native-full || "$mode" == native-resident ]]; then
    sha=${8:?SHA-256 of the archive supplied by the USB peer}
    [[ "$sha" =~ ^[0-9a-f]{64}$ ]]
    printf '%s\n' "$sha" > "$stock_root/marble-initrd/native-root.sha256"
    printf '%s\n' "$runtime_version" > "$stock_root/marble-initrd/native-root.version"
    install -m 0755 "$platform/fetch-native-root.sh" "$stock_root/marble-initrd/fetch-full-root"
    install -m 0755 "$platform/../device/base/netboot-full-session.sh" "$stock_root/marble-initrd/native-full-session"
    install -m 0755 "$platform/../device/base/probe-native-sailfish.sh" "$stock_root/marble-initrd/native-identity"
    install -m 0755 "$platform/../device/base/live-sailfish-session.sh" "$stock_root/marble-initrd/native-sailfish-session"
    install -m 0755 "$platform/../device/base/netboot-native-hal-storage.sh" "$stock_root/marble-initrd/native-hal-storage"
    if [[ "$mode" == native-resident ]]; then
        : > "$stock_root/marble-initrd/resident"
    fi
    if [[ -n ${9:-} ]]; then
        display=$(realpath "$9")
        (
            cd "$display/modules"
            sha256sum -c SHA256SUMS
        )
        cp -a "$display/modules" "$stock_root/marble-initrd/display-modules"
        install -m 0755 "$display/probe-native-drm" "$stock_root/marble-initrd/probe-native-drm"
        install -m 0755 "$platform/../device/graphics/netboot-native-display.sh" "$stock_root/marble-initrd/native-display-session"
        if [[ -s "$display/graphics.SHA256SUMS" ]]; then
            (cd "$display" && sha256sum -c graphics.SHA256SUMS)
            tar -tzf "$display/native-weston.tar.gz" >/dev/null
            tar -tzf "$display/native-graphics.tar.gz" >/dev/null
            install -m 0644 "$display/native-weston.tar.gz" "$stock_root/marble-initrd/native-weston.tar.gz"
            install -m 0644 "$display/native-graphics.tar.gz" "$stock_root/marble-initrd/native-graphics.tar.gz"
            install -m 0755 "$platform/../device/graphics/netboot-native-compositor.sh" "$stock_root/marble-initrd/native-compositor"
            install -m 0755 "$platform/../device/graphics/netboot-native-lipstick.sh" "$stock_root/marble-initrd/native-lipstick"
            cc -O2 -Wall -Wextra -Werror -static -s "$platform/../device/graphics/probe-native-touch.c" \
                -o "$stock_root/marble-initrd/probe-native-touch"
        fi
        if [[ -s "$display/gpu.SHA256SUMS" ]]; then
            (cd "$display" && sha256sum -c gpu.SHA256SUMS)
            tar -tzf "$display/native-gpu.tar.gz" >/dev/null
            install -m 0644 "$display/native-gpu.tar.gz" "$stock_root/marble-initrd/native-gpu.tar.gz"
            install -m 0755 "$platform/../device/graphics/netboot-native-gpu.sh" "$stock_root/marble-initrd/native-gpu-probe"
        fi
        if [[ "$mode" == native-resident && -s "$display/debug.SHA256SUMS" ]]; then
            (cd "$display" && sha256sum -c debug.SHA256SUMS)
            tar -tzf "$display/native-debug.tar.gz" >/dev/null
            install -m 0644 "$display/native-debug.tar.gz" "$stock_root/marble-initrd/native-debug.tar.gz"
            install -m 0755 "$platform/../device/base/netboot-native-ssh.sh" "$stock_root/marble-initrd/native-ssh"
        fi
    fi
    if [[ "$mode" == native-resident ]]; then
        test -s "$stock_root/marble-initrd/native-graphics.tar.gz"
    fi
fi

bash "$platform/build-sailfish-ram-root.sh" "$sdk" "$output/sailfish" stock-gki
root="$output/sailfish/rootfs"
mkdir "$root/android"
ln -s os-release "$root/etc/initrd-release"
ln -sfn /android/marble-initrd/busybox "$root/bin/busybox"
if [[ "$mode" == native-usb ]]; then
    touch "$root/bin/marble-native-usb"
    sed -i '/^exec \/usr\/lib\/systemd\/systemd$/i\
if /bin/busybox sh /android/marble-initrd/usb-witness keep; then\
    /bin/busybox mkdir -p /marble-usb\
    if IFS=: read -r major minor < /sys/class/tty/ttyGS0/dev; then\
        /bin/busybox mknod /marble-usb/tty c "$major" "$minor"\
        IFS= read -r run_id < /android/marble-initrd/usb-probe-id\
        /bin/busybox timeout 2 /bin/sh -c '\''printf "marble-native-usb|phase=before-systemd|id=%s\\n" "$1" > /marble-usb/tty'\'' sh "$run_id" || :\
    fi\
fi' "$root/init"
fi
if [[ "$mode" == native-ecm ]]; then
    touch "$root/bin/marble-$mode"
    sed -i '/^exec \/usr\/lib\/systemd\/systemd$/i\
/bin/busybox sh /android/marble-initrd/usb-witness netkeep || :' "$root/init"
fi
if [[ "$mode" == native-full || "$mode" == native-resident ]]; then
    sed -i '/^exec \/usr\/lib\/systemd\/systemd$/c\
/bin/busybox sh /android/marble-initrd/usb-witness netkeep || :\
exec /bin/busybox sh /android/marble-initrd/fetch-full-root direct' "$root/init"
fi
systemctl=/usr/bin/systemctl
chroot "$sdk" /lib/ld-linux-aarch64.so.1 --list "$systemctl" |
    awk '$2 == "=>" && $3 ~ /^\// {print $3}' > "$output/systemctl-libraries.list"
while IFS= read -r item; do
    install -D -m "$(stat -Lc %a "$sdk$item")" "$sdk$item" "$root$item"
done < <(printf '%s\n' "$systemctl"; LC_ALL=C sort -u "$output/systemctl-libraries.list")

cc -O2 -Wall -Wextra -Werror -static -s "$platform/systemd-return-android.c" \
    -o "$stock_root/marble-initrd/return-android"
cc -O2 -Wall -Wextra -Werror -static -s "-DWITNESS_ID=\"$id\"" "-DSAILFISH_VERSION=\"$sdk_version\"" \
    -x c - -o "$root/bin/record-systemd" <<'C'
#include <stdio.h>
#include <unistd.h>

int main(void)
{
    const char marker[] = "marble-preinit-" WITNESS_ID "-systemd-" SAILFISH_VERSION;
    if (setdomainname(marker, sizeof(marker) - 1) < 0) {
        perror("setdomainname");
        return 1;
    }
    puts(marker);
    return 0;
}
C
printf '%s\n' "$sdk_version" > "$root/etc/marble-early-runtime-version"
cat > "$root/bin/verify-sailfish" <<'SH'
#!/bin/sh
set -eu
. /etc/sailfish-release
IFS= read -r init < /proc/1/comm
IFS= read -r expected_release < /etc/marble-early-runtime-version
[ "$ID:$VERSION_ID:$init" = "sailfishos:$expected_release:systemd" ]
marker=$(/bin/record-systemd)
printf '%s\n' "$marker"
printf '<5>%s|pid1=systemd\n' "$marker" >/dev/kmsg
if [ -e /bin/marble-native-ecm ]; then
    if [ -d /marble-net/www ]; then
        IFS= read -r run_id < /android/marble-initrd/usb-probe-id
        IFS= read -r boot_id < /proc/sys/kernel/random/boot_id
        printf 'marble_native_ecm=ready|id=%s|pid1=systemd|boot_id=%s|release=%s\n' \
            "$run_id" "$boot_id" "$VERSION_ID" > /marble-net/status
        /bin/busybox mv /marble-net/status /marble-net/www/status
        /bin/busybox sleep 12
    fi
    exec /bin/busybox reboot -f
fi
gadget=/config/usb_gadget/marble_witness
if [ -e /bin/marble-native-usb ] && [ -r "$gadget/UDC" ]; then
    IFS= read -r run_id < /android/marble-initrd/usb-probe-id
    IFS= read -r boot_id < /proc/sys/kernel/random/boot_id
    if [ -c /marble-usb/tty ]; then
        /bin/busybox timeout 3 /bin/sh -c 'printf "marble-native-usb|phase=pid1|id=%s|boot_id=%s|release=%s\n" "$1" "$2" "$3" > /marble-usb/tty' \
            sh "$run_id" "$boot_id" "$VERSION_ID" || :
    fi
    udc=$(/bin/busybox cat "$gadget/UDC")
    if [ -n "$udc" ] &&
        printf '\n' > "$gadget/UDC" &&
        printf 'marble-pid1-%s-%s-%s\n' "$run_id" "$boot_id" "$VERSION_ID" > "$gadget/strings/0x409/serialnumber" &&
        printf '%s\n' "$udc" > "$gadget/UDC"; then
        /bin/busybox sleep 6
    fi
    /bin/busybox sh /android/marble-initrd/usb-witness cleanup
fi
if [ -e /bin/marble-native-usb ]; then
    exec /bin/busybox reboot -f
fi
exec /usr/bin/systemctl --no-block switch-root /android /marble-initrd/return-android
SH
chmod 0755 "$root/bin/verify-sailfish"

cc -O2 -Wall -Wextra -Werror -static -s "-DWITNESS_ID=\"$id\"" "${loader_flags[@]}" \
    "$platform/systemd-init-loader.c" -o "$stock_root/init"
(
    cd "$root"
    find . -print0 | LC_ALL=C sort -z |
        cpio --null -o -H newc --owner 0:0 --quiet | xz -7 --check=crc32 > "$stock_root/marble-initrd/userspace.cpio.xz"
)
(
    cd "$stock_root"
    find . -print0 | LC_ALL=C sort -z |
        cpio --null -o -H newc --owner 0:0 --quiet | gzip -9 > "$output/witness.cpio.gz"
)
bash "$platform/pack-stock-gki-ramdisk.sh" "$stock" "$mkbootimg" "$output/witness.cpio.gz" "$output/packed" "$kernel"
