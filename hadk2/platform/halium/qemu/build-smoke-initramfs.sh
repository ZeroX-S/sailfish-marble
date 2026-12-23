#!/bin/bash
# Build a diskless ARM64 test initramfs in an ARM64 Linux build VM.
set -euo pipefail

if (( $# < 3 || $# > 5 )); then
    echo "usage: $0 OUTPUT LXC_RPM LXC_LIBS_RPM [HALIUM_GSI_IMG [VENDOR_IMG]]" >&2
    exit 2
fi

output=$(realpath -m "$1")
lxc_rpm=$(realpath "$2")
lxc_libs_rpm=$(realpath "$3")
gsi=${4:-}
vendor_image=${5:-}
source_dir=$(cd "$(dirname "$0")" && pwd)
package_dir=$(dirname "$source_dir")
[ "$(uname -m)" = aarch64 ] || { echo "ARM64 Linux builder required" >&2; exit 1; }
[ ! -e "$output" ] || { echo "output already exists: $output" >&2; exit 1; }
if [[ -n "$vendor_image" && -z "$gsi" ]]; then
    echo "a supplied vendor image requires the Halium GSI" >&2
    exit 2
fi

scratch=$(mktemp -d)
trap 'rm -rf -- "$scratch"' EXIT
root=$scratch/root
images=$root/var/lib/lxc/android
mkdir -p "$root"/{android,system,vendor,apex,dev,proc,sys,run,etc/marble-halium,bin} "$images"
for package in "$lxc_rpm" "$lxc_libs_rpm"; do
    (cd "$root" && rpm2cpio "$package" | cpio -idm --quiet --no-absolute-filenames)
done

install -m 0755 /bin/busybox "$root/bin/busybox"
file "$root/bin/busybox" | grep -q 'ARM aarch64.*statically linked'
for applet in cat chmod cp ln ls mkdir readlink rm sleep stat touch tty uname; do
    ln -s busybox "$root/bin/$applet"
done

copy_deps()
{
    local tool=$1
    local dependencies library
    dependencies=$(LD_LIBRARY_PATH="$root/usr/lib64" ldd "$tool")
    if echo "$dependencies" | grep -q 'not found'; then
        echo "$dependencies" >&2
        return 1
    fi
    while IFS= read -r library; do
        [[ "$library" == "$root/"* || -e "$root$library" ]] && continue
        install -D -m0755 "$(readlink -f "$library")" "$root$library"
    done < <(echo "$dependencies" | awk '{for (i=1;i<=NF;i++) if ($i ~ /^\//) {print $i; break}}')
}

# Use the builder's shell independently of BusyBox applet dispatch. The
# Sailfish RPM uses the external util-linux mount and umount implementations.
install -m 0755 "$(readlink -f /bin/sh)" "$root/bin/sh"
copy_deps /bin/sh

for tool in awk blkid grep mount mountpoint sha256sum umount; do
    path=$(command -v "$tool")
    install -m 0755 "$(readlink -f "$path")" "$root/bin/$tool"
    copy_deps "$path"
done
for tool in lxc-start lxc-stop lxc-wait lxc-info lxc-attach; do
    copy_deps "$root/usr/bin/$tool"
done

install -m 0755 "$source_dir/init.sh" "$root/init"
install -m 0755 "$source_dir/notify.sh" "$root/bin/systemd-notify"
for script in mount start; do
    install -D -m0755 "$package_dir/sparse/usr/bin/droid/marble-halium-$script.sh" \
        "$root/usr/bin/droid/marble-halium-$script.sh"
done
install -D -m0644 "$package_dir/sparse/usr/share/marble-halium/android.conf" \
    "$root/usr/share/marble-halium/android.conf"
install -m0644 "$root/usr/share/marble-halium/android.conf" "$images/config"

if [[ -n "$vendor_image" ]]; then
    cp -- "$vendor_image" "$images/vendor.img"
    echo real > "$root/marble-halium-vendor-source"
else
    mkdir -p "$scratch/vendor/etc/selinux"
    printf 'ro.product.vendor.device=marble\nro.vndk.version=32\n' > "$scratch/vendor/build.prop"
    # Android init reads this text even with SELinux disabled. The fixture
    # supplies a version and no device policies or hardware services.
    printf '32.0\n' > "$scratch/vendor/etc/selinux/plat_sepolicy_vers.txt"
    touch "$scratch/vendor/etc/selinux/vendor_property_contexts"
    mkfs.ext4 -q -F -d "$scratch/vendor" "$images/vendor.img" 8M
    echo synthetic > "$root/marble-halium-vendor-source"
fi

if [[ -n "$gsi" ]]; then
    cp -- "$gsi" "$images/android-rootfs.img"
    echo gsi > "$root/marble-halium-smoke-mode"
else
    mkdir -p "$scratch/android/system/bin"
    gcc -static -O2 -Wall -Wextra -Werror "$source_dir/binder-witness.c" -o "$scratch/android/system/bin/init"
    ln -s /system/bin/init "$scratch/android/init"
    printf 'ro.build.version.sdk=32\n' > "$scratch/android/system/build.prop"
    mkfs.ext4 -q -F -d "$scratch/android" "$images/android-rootfs.img" 8M
    echo binder-witness > "$root/marble-halium-smoke-mode"
fi
(cd "$images" && sha256sum android-rootfs.img vendor.img) > "$root/etc/marble-halium/images.sha256"

(cd "$root" && find . -print0 | LC_ALL=C sort -z | cpio --null --quiet -o --format=newc --owner=0:0) |
    gzip -1 > "$scratch/initramfs.gz"
mv -- "$scratch/initramfs.gz" "$output"
sha256sum "$output"
