#!/usr/bin/env bash
set -euo pipefail
scripts=$(cd -- "$(dirname -- "$0")" && pwd)
project=$(cd "$scripts/../.." && pwd)
revision=${MARBLE_PACKAGING_REVISION:-v2}
[[ $revision =~ ^v[0-9]+$ ]]
output=$project/work/builds/marble-rootfs-$revision
archive=sailfish-marble-5.3.0.22-$revision-rootfs.tar.zst
(
    cd "$output"
    shasum -a 256 -c SHA256SUMS
)
hal=$project/work/builds/standalone-hal-v1
firmware=$project/work/builds/cross-device-core-v1/fixtures
scratch=$(mktemp -d "$output/.qemu.XXXXXX")
work=/var/lib/marble-hadk/build-p11-packaging
job=$(limactl shell marble-hadk -- mktemp -d "$work/hvf.XXXXXX")
trap 'limactl shell marble-hadk -- sudo python3 -c "import shutil,sys; shutil.rmtree(sys.argv[1])" "$job"; python3 -c "import shutil,sys; shutil.rmtree(sys.argv[1])" "$scratch"' EXIT
tar_pipe() {
    COPYFILE_DISABLE=1 tar --no-xattrs --no-acls -C "$1" -cf - "${@:2}" |
        limactl shell marble-hadk -- tar -xf - -C "$job"
}
tar_pipe "$output" "$archive"
tar_pipe "$output/evidence" marble-packages.txt graphics.sha256 graphics-links.txt
tar_pipe "$hal" marble-hal.erofs marble-hal.verity marble-hal.manifest SHA256SUMS
tar_pipe "$firmware" modem_a.vfat bluetooth_a.vfat dsp_a.ext4
tar_pipe "$scripts" prepare-qemu.sh prepare-qemu-usb.sh qemu-guest.sh qemu-sandbox.c
limactl shell marble-hadk -- bash -c '
    cd "$1"
    grep -E "  marble-hal\.(erofs|verity|manifest)$" SHA256SUMS | sha256sum -c
    sudo bash prepare-qemu.sh "$2"
' _ "$job" "$archive" > "$output/evidence/hvf-preparation.txt" 2>&1
limactl shell marble-hadk -- sudo tar --sparse -C "$job" -cf - marble-qemu.raw |
    tar -xf - -C "$scratch"
python3 "$scripts/run-hvf.py" "$scratch" "$output/evidence/hvf-serial.log"
