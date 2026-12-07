#!/bin/sh
# Run in the ARM64 Lima build directory after building the two verified image files.
set -eu
case "$#:${4:-}" in 3:|4:--initrd-only) ;; *) echo "usage: $0 BUILD_OUTPUT HAL_SOURCE_DIR FIXTURE_OUTPUT [--initrd-only]" >&2; exit 2 ;; esac
output=$(realpath "$1")
source_dir=$(realpath "$2")
mkdir -p "$3"
result=$(realpath "$3")
temp=$(mktemp -d "$result/.fixture-XXXXXX")
trap 'rm -rf -- "$temp"' EXIT
root=$temp/initramfs
disk=$temp/disk
mkdir -p "$root/bin" "$disk"
install -m755 "$source_dir/qemu-guest-check.sh" "$root/init"
install -m755 "$(command -v busybox)" "$root/bin/busybox"
for name in sh awk blockdev cat chroot cp cut dd dmesg env grep ln mkdir mount \
    od poweroff readlink rm sha256sum sleep stat sync touch umount uname wc; do
    ln -s busybox "$root/bin/$name"
done
for name in dmsetup losetup mountpoint; do
    binary=$(command -v "$name")
    install -m755 "$binary" "$root/bin/$name"
    ldd "$binary" | awk '{for (i=1;i<=NF;i++) if ($i ~ /^\//) print $i}' |
    while IFS= read -r lib; do install -D -m755 "$lib" "$root$lib"; done
done
cc -O2 -Wall -Wextra -Werror -static "$source_dir/check-xattrs.c" -o "$root/bin/check-xattrs"
android_runtime=${MARBLE_ANDROID_RUNTIME_LIB:-/var/lib/marble-hadk/android-source/prebuilts/runtime/mainline/runtime/sdk/android/arm64/lib}
cc -O2 -Wall -Wextra -Werror -fPIE -pie -nostdlib -U_FORTIFY_SOURCE -fno-stack-protector \
    -Wl,--dynamic-linker,/system/bin/bootstrap/linker64 \
    "$android_runtime/crtbegin_dynamic.o" "$source_dir/check-camera-loader.c" \
    -L"$android_runtime" -lc -ldl "$android_runtime/crtend_android.o" -o "$root/check-camera-loader"
python3 - "$output/closure-audit.json" "$root" <<'PYTHON'
import base64
import json
from pathlib import Path
import sys
audit = json.loads(Path(sys.argv[1]).read_text())
root = Path(sys.argv[2])
with (root / "xattrs").open("w") as stream:
    for path, node in audit["paths"].items():
        for name, value in node["xattrs_base64"].items():
            print(path, name, base64.b64decode(value).hex(), sep="\t", file=stream)
with (root / "plugin-roots").open("w") as stream:
    for path in audit["elf_dependencies"]:
        if path.startswith("vendor/lib64/") and any(
            reason.endswith(":plugins") or reason.startswith("ELF_LITERAL:")
            for reason in audit["paths"][path]["included_by"]
        ):
            print(f"/{path}", file=stream)
PYTHON
if [ -s "$source_dir/camera-frame-probe" ]; then
    install -m755 "$source_dir/camera-frame-probe" "$root/camera-frame-probe"
fi
(cd "$root"; find . -print0 | sort -z | cpio -0 -o -H newc | gzip -n > "$temp/initramfs.cpio.gz")
mv "$temp/initramfs.cpio.gz" "$result/"
[ "$#" -ne 4 ] || exit 0

for path in marble-hal.manifest marble-hal.erofs marble-hal.verity closure-manifest.txt; do
    ln "$output/$path" "$disk/$path"
done
cp "$source_dir/fingerprint-ld.config" "$disk/fingerprint-ld.config"
python3 - "$source_dir/closure-spec.json" "$output/closure-audit.json" "$disk" <<'PY'
from pathlib import Path
import json
import sys

spec = json.loads(Path(sys.argv[1]).read_text())
audit = json.loads(Path(sys.argv[2]).read_text())
disk = Path(sys.argv[3])


def android(path):
    if path.startswith("system/system/"):
        return "/" + path.removeprefix("system/")
    return "/" + path


wide = {"modem_volte_gnss_tee", "camera_graphics"}
narrow_modem = {"vendor/bin/ssgtzd", "vendor/bin/tftp_server"}
with (disk / "domains").open("w") as domains, (disk / "loader-roots").open("w") as roots:
    for domain, node in spec["domains"].items():
        count = sum(any(reason.startswith(domain + ":") for reason in path["included_by"])
                    for path in audit["paths"].values())
        print(domain, count, file=domains)
        for path in node["entrypoints"]:
            if not path.endswith("/linker64"):
                mode = "wide" if domain in wide and path not in narrow_modem else "base"
                print(mode, android(path), file=roots)
    for path in (
        "vendor/lib64/hw/camera.qcom.so",
        "vendor/lib64/hw/camera.xiaomi.so",
        "vendor/lib64/hw/com.qti.chi.override.so",
        "vendor/lib64/hw/gralloc.default.so",
        "vendor/lib64/hw/android.hardware.graphics.mapper@4.0-impl-qti-display.so",
        "vendor/lib64/libar-pal.so",
        "vendor/lib64/libagm.so",
        "vendor/lib64/hw/fingerprint.goodix.default.so",
        "vendor/lib64/qcrild_libqcrilnr.so",
    ):
        print("wide" if "/camera" in path or "chi.override" in path else "base", android(path), file=roots)
with (disk / "symlinks").open("w") as links:
    for path, entry in audit["paths"].items():
        if entry["link"] is not None:
            print("runtime" if path in audit["external_links"] else "image", android(path), file=links)
pins = spec["pinned_inputs"]["work/builds/fingerprint-v3-fix2/payload/OTA-SHA256SUMS"]
with (disk / "fingerprint-ota-pins").open("w") as stream:
    for source, digest in sorted(pins.items()):
        print(f"{digest}  {source}", file=stream)
PY
bytes=$(du -sb "$disk" | cut -f1)
truncate -s "$((bytes + 128 * 1024 * 1024))" "$temp/fixture.ext4"
mke2fs -q -F -m 0 -b 4096 -N 512 -t ext4 -O ^has_journal,^orphan_file,^metadata_csum_seed -d "$disk" "$temp/fixture.ext4"
mv "$temp/fixture.ext4" "$result/"
