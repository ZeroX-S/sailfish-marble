#!/bin/bash
# Run the packaged Sailfish root's systemd and Halium units in a diskless guest.
set -euo pipefail

if (( $# < 4 || $# > 5 )); then
    echo "usage: $0 OUTPUT SAILFISH_CANDIDATE_ROOT HALIUM_GSI_IMG VENDOR_IMG [EXPECTED_SAILFISH_RELEASE]" >&2
    exit 2
fi

output=$(realpath -m "$1")
candidate=$(realpath "$2")
gsi=$(realpath "$3")
vendor=$(realpath "$4")
expected_release=${5:-5.3.0.22}
source_dir=$(cd "$(dirname "$0")" && pwd)
[ "$EUID" = 0 ] || { echo "root is required to preserve the packaged rootfs ownership" >&2; exit 1; }
[ ! -e "$output" ] || { echo "output already exists: $output" >&2; exit 1; }
grep -qx 'ID=sailfishos' "$candidate/etc/sailfish-release"
grep -Fxq "VERSION_ID=$expected_release" "$candidate/etc/sailfish-release"
[ -x "$candidate/usr/lib/systemd/systemd" ]
[ -f "$candidate/usr/lib/systemd/system/droid-hal-init.service.d/90-marble.conf" ]

scratch=$(mktemp -d)
trap 'rm -rf -- "$scratch"' EXIT
root=$scratch/root
cp -a --reflink=auto "$candidate" "$root"

for directory in dev etc/marble-halium proc run sys var/lib/lxc/android; do
    mkdir -p "$root/$directory"
done
images=$root/var/lib/lxc/android
[ ! -e "$images/android-rootfs.img" ] && [ ! -e "$images/vendor.img" ]
cp -- "$gsi" "$images/android-rootfs.img"
cp -- "$vendor" "$images/vendor.img"
(cd "$images" && sha256sum android-rootfs.img vendor.img) > "$root/etc/marble-halium/images.sha256"

install -m 0755 "$source_dir/systemd-init.sh" "$root/marble-halium-qemu-init"
install -m 0755 "$source_dir/systemd-witness.sh" "$root/marble-halium-qemu-witness"
printf '%s\n' "$expected_release" > "$root/marble-halium-qemu-release"
cat > "$root/usr/lib/systemd/system/marble-halium-qemu.target" <<'UNIT'
[Unit]
Description=Marble Halium QEMU systemd test
DefaultDependencies=no
Wants=marble-halium-qemu-witness.service
UNIT
cat > "$root/usr/lib/systemd/system/marble-halium-qemu-witness.service" <<'UNIT'
[Unit]
Description=Validate Sailfish PID1, Halium Android property and shutdown
DefaultDependencies=no
Wants=droid-hal-init.service
After=droid-hal-init.service

[Service]
Type=oneshot
ExecStart=/marble-halium-qemu-witness
StandardOutput=tty
StandardError=tty
TTYPath=/dev/console
TimeoutStartSec=60
UNIT

(cd "$root" && find . -print0 | LC_ALL=C sort -z | cpio --null --quiet -o --format=newc) |
    gzip -1 > "$scratch/initramfs.gz"
mv -- "$scratch/initramfs.gz" "$output"
sha256sum "$output"
