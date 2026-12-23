#!/usr/bin/env bash
set -euo pipefail

platform=$(cd "$(dirname "$0")" && pwd)
inputs=$(realpath "$1")
mkbootimg=$(realpath "$2")
output=$(realpath -m "$3")
probe_id=$4
sailfish_target=${5:-}
vendor_dlkm=$(realpath "${6:?signed LineageOS vendor_dlkm image is required}")
module_order=${7:-usb}
[[ "$probe_id" =~ ^[0-9a-f]{16}$ ]]
[[ "$module_order" == usb || "$module_order" == vendor-first-stage ]]
mkdir -- "$output"
rootfs=$output/rootfs
mkdir -p "$rootfs/probe-bin"

(
    cd "$inputs"
    sha256sum -c <<'SUMS'
6e723ec7f6ac71468d1e1de91e472e18cc8e2cd6699929b3b5e8f7c7163f06a2  boot.img
874b4e8d5c73e1db1a5726422a9084d3ee2fb8f1fc1566982f5b40b02d767bc3  vendor_boot.img
SUMS
)
printf '%s  %s\n' 72640b94f6bad33a545ab3f512b71a4ec76f26c63671230b8495864762192fa9 "$vendor_dlkm" | sha256sum -c

python3 "$(dirname "$mkbootimg")/unpack_bootimg.py" --boot_img "$inputs/boot.img" --out "$output/boot"
python3 "$(dirname "$mkbootimg")/unpack_bootimg.py" --boot_img "$inputs/vendor_boot.img" --out "$output/vendor-boot"
file /bin/busybox | grep -E 'ARM aarch64.*statically linked'
install -m 0755 /bin/busybox "$rootfs/probe-bin/busybox"
install -m 0755 "$platform/ramdisk-init.sh" "$rootfs/init"
install -m 0644 "$platform/ramdisk-modules.list" "$rootfs/probe-modules"
printf '%s\n' "$probe_id" > "$rootfs/probe-id"

if [[ -n "$sailfish_target" ]]; then
    grep -Fx 'ID=sailfishos' "$sailfish_target/etc/sailfish-release"
    runtime=$rootfs/sailfish
    files=(/bin/sh /lib/ld-linux-aarch64.so.1 /lib64/libc.so.6 /usr/lib64/libtinfo.so.6 /etc/sailfish-release)
    for path in "${files[@]}"; do
        install -D -m "$(stat -Lc %a "$sailfish_target$path")" "$sailfish_target$path" "$runtime$path"
    done
    chroot "$runtime" /bin/sh -c 'set -e; . /etc/sailfish-release; test "$ID" = sailfishos; printf "sailfish_runtime=%s\n" "$VERSION_ID"'
fi

(
    mkdir "$output/module-input"
    cd "$output/module-input"
    lz4 -dc "$output/vendor-boot/vendor_ramdisk01" |
        cpio -id --quiet --no-absolute-filenames 'lib/modules' 'lib/modules/*'
    test -s lib/modules/dwc3-msm.ko
    test -s lib/modules/modules.dep
)

mkdir "$output/dlkm-modules"
debugfs -R "rdump /lib/modules $output/dlkm-modules" "$vendor_dlkm"
test -s "$output/dlkm-modules/modules/arm_smmu.ko"

python3 - "$output/module-input/lib/modules" "$output/dlkm-modules/modules" "$rootfs/lib/modules" "$rootfs/probe-modules" "$module_order" <<'PY'
from pathlib import Path
import shutil
import sys

vendor_modules, dlkm_modules, destination, list_path = map(Path, sys.argv[1:5])
order = sys.argv[5]
dependencies = {}
module_paths = {}
for source in (vendor_modules, dlkm_modules):
    for row in (source / 'modules.dep').read_text().splitlines():
        name, _, required = row.partition(':')
        module = Path(name).name
        if module not in dependencies and (source / module).is_file():
            dependencies[module] = [Path(path).name for path in required.split()]
            module_paths[module] = source / module

names = list_path.read_text().splitlines()
if order == 'vendor-first-stage':
    names = (vendor_modules / 'modules.load').read_text().splitlines() + names
    names = list(dict.fromkeys(Path(name.strip()).stem for name in names if name.strip()))
    list_path.write_text('\n'.join(names) + '\n')
roots = [name + '.ko' for name in names]
if not set(roots) <= dependencies.keys():
    raise SystemExit(f'Modules missing from signed vendor archive: {set(roots) - dependencies.keys()}')

selected = set()
pending = roots.copy()
while pending:
    module = pending.pop()
    if module not in selected:
        selected.add(module)
        pending.extend(dependencies[module])

destination.mkdir(parents=True)
for module in sorted(selected):
    shutil.copyfile(module_paths[module], destination / module)
(destination / 'modules.dep').write_text(''.join(
    f'{module}: {" ".join(dependencies[module])}\n' for module in sorted(selected)
))
print(f'staged_usb_modules={len(selected)}')
PY

(
    cd "$rootfs"
    find . -print0 | LC_ALL=C sort -z | cpio --null -o --format newc --owner 0:0 --quiet |
        lz4 -l -12 - "$output/ramdisk.lz4"
)

python3 "$mkbootimg" --header_version 4 --os_version 15.0.0 --os_patch_level 2025-09 \
    --kernel "$output/boot/kernel" --ramdisk "$output/ramdisk.lz4" \
    --cmdline 'panic=10' -o "$output/boot.img"
(
    cd "$output"
    sha256sum boot.img ramdisk.lz4 > SHA256SUMS
    printf '%s\n' "$probe_id" > probe-id
    sha256sum -c SHA256SUMS
)
