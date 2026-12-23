#!/usr/bin/env bash
# Build an ABL chainload image that enters U-Boot Fastboot automatically.
set -euo pipefail

mode=boot
capsule=
case "${1:-}" in
    --diagnose|--diagnose-load|--fit|--post-usb) mode=${1#--}; shift ;;
    --ufs-fit)
        [[ $# -ge 2 ]]
        mode=ufs-fit
        capsule=$(realpath "$2")
        shift 2
        ;;
esac
transport_bytes=0x1bec000
if [[ ${1:-} == --transport-bytes && $mode == post-usb && $# -ge 2 ]]; then
    transport_bytes=$2
    shift 2
fi
if [[ $# -lt 3 || $# -gt 4 ]]; then
    printf 'Usage: %s [--diagnose|--diagnose-load|--fit|--post-usb [--transport-bytes SIZE]|--ufs-fit CAPSULE] UBOOT_SOURCE_TARBALL MKBOOTIMG NEW_OUTPUT [JOBS]\n' "$0" >&2
    exit 2
fi
script_dir=$(cd -- "$(dirname -- "$0")" && pwd -P)
source_tar=$(realpath "$1")
mkbootimg=$(realpath "$2")
output=$(realpath -m "$3")
jobs=${4:-4}
commit=4e1c8502a39213eca383b11bdb716749c2953d76
archive_sha=c6cd953669b5884e93f9bafa1d2262b2dde745af54fa64a24543fb52762dd757
[[ $(uname -s) == Linux && $(uname -m) == aarch64 && $jobs =~ ^[1-9][0-9]*$ ]]
[[ ! -e $output && ! -L $output ]]
printf '%s  %s\n' "$archive_sha" "$source_tar" | sha256sum -c -
if [[ $mode = ufs-fit ]]; then
    python3 "$script_dir/prepare-ufs-fit-capsule.py" --check "$capsule"
fi

work=$(mktemp -d "${output%/*}/.marble-abl-build.XXXXXX")
trap 'rm -rf "$work"' EXIT
tree=$work/source
bundle=$work/bundle
mkdir "$tree" "$bundle"
tar -xzf "$source_tar" --strip-components=1 -C "$tree"
cd "$tree"
if [[ $mode = ufs-fit ]] && grep -Fxq 'v9_handoff_fdt=current-abl' "$capsule/SOURCE"; then
    cp "$script_dir/uboot-marble-abl-fdt.h" arch/arm/mach-snapdragon/
    python3 - <<'PY'
from pathlib import Path
path = Path("arch/arm/mach-snapdragon/board.c")
text = path.read_text()
marker = "/* Stolen from arch/arm/mach-apple/board.c */\nint board_late_init(void)"
call = "\tqcom_show_boot_context();\n"
if text.count(marker) != 1 or text.count(call) != 1:
    raise SystemExit("Unexpected pinned Qualcomm late-init source")
text = text.replace(marker, '#include "uboot-marble-abl-fdt.h"\n\n' + marker)
text = text.replace(call, call + "\tmarble_preserve_abl_fdt();\n")
path.write_text(text)
PY
fi

cat > board/qualcomm/xiaomi-marble.env <<'ENV'
bootdelay=-2
stdin=serial,button-kbd
stdout=serial,vidconsole
stderr=serial,vidconsole
ENV
if [[ $mode = ufs-fit ]]; then
    filename=stage1-abl-ufs-fit.img
    cp "$capsule/uboot.env" board/qualcomm/xiaomi-marble.env
elif [[ $mode == post-usb ]]; then
    filename=stage1-abl-post-usb.img
    transport_hex=$(python3 - "$transport_bytes" <<'PY'
import sys

size = int(sys.argv[1], 0)
if size < 8192 or size > 0x7000000 or size % 4096:
    raise SystemExit("Transport size must be page-aligned and fit in the Fastboot buffer")
print(f"{size:x}")
PY
)
    printf 'marble_expected_fit_size=%s\n' "$transport_hex" >> board/qualcomm/xiaomi-marble.env
    cat >> board/qualcomm/xiaomi-marble.env <<'ENV'
bootcmd=setenv filesize; setenv marble_fastboot_continued; if fastboot -l $fastboot_addr_r usb 0; then run marble_boot_after_usb; fi; reset
marble_boot_after_usb=if test "$marble_fastboot_continued" = yes && test "$filesize" = "$marble_expected_fit_size" && test "$kernel_addr_r" = a76400000; then echo marble_uboot_handoff=usb-unregistered; setenv bootargs; setexpr marble_fit_addr $fastboot_addr_r + 1000; bootm $marble_fit_addr; else echo marble_uboot_handoff=blocked-staging-or-layout; fi
fastboot_bootcmd=echo marble_uboot_handoff=use-stage-and-continue
ENV
elif [[ $mode == fit ]]; then
    filename=stage1-abl-fit.img
    cat >> board/qualcomm/xiaomi-marble.env <<'ENV'
bootcmd=if fastboot -l $fastboot_addr_r usb 0; then sleep 1; fastboot -l $fastboot_addr_r usb 0; fi; reset
fastboot_bootcmd=if test "$kernel_addr_r" = a76400000; then setenv bootargs; setexpr marble_fit_addr $fastboot_addr_r + 1000; bootm $marble_fit_addr; else echo marble_fit=blocked-ram-layout; fi
ENV
elif [[ $mode == diagnose-load ]]; then
    filename=stage1-abl-diagnose-load.img
    cat >> board/qualcomm/xiaomi-marble.env <<'ENV'
bootcmd=if fastboot -l $fastboot_addr_r usb 0; then sleep 1; fastboot -l $fastboot_addr_r usb 0; fi; reset
fastboot_bootcmd=echo marble_uboot_diag=entered; printenv fastboot_addr_r kernel_addr_r ramdisk_addr_r fdt_addr_r; if abootimg addr $fastboot_addr_r && bootm start $fastboot_addr_r; then if bootm loados && bootm ramdisk && bootm prep; then echo marble_uboot_diag=prepared-no-jump; fdt print /chosen linux,initrd-start; fdt print /chosen linux,initrd-end; else echo marble_uboot_diag=prepare-failed; fi; else echo marble_uboot_diag=bootm-start-failed; fi; echo marble_uboot_diag=reentering-fastboot
ENV
elif [[ $mode == diagnose ]]; then
    filename=stage1-abl-no-jump.img
    cat >> board/qualcomm/xiaomi-marble.env <<'ENV'
bootcmd=if fastboot -l $fastboot_addr_r usb 0; then sleep 1; fastboot -l $fastboot_addr_r usb 0; fi; reset
fastboot_bootcmd=echo marble_uboot_diag=entered; printenv fastboot_addr_r kernel_addr_r ramdisk_addr_r fdt_addr_r; if abootimg addr $fastboot_addr_r; then if bootm start $fastboot_addr_r; then echo marble_uboot_diag=bootm-start-ok; else echo marble_uboot_diag=bootm-start-failed; fi; else echo marble_uboot_diag=abootimg-address-failed; fi; echo marble_uboot_diag=reentering-fastboot
ENV
else
    filename=stage1-abl-autofastboot.img
    cat >> board/qualcomm/xiaomi-marble.env <<'ENV'
bootcmd=fastboot -l $fastboot_addr_r usb 0; reset
fastboot_bootcmd=if abootimg addr $fastboot_addr_r; then bootm $fastboot_addr_r; fi
ENV
fi

if [[ $mode == post-usb ]]; then
    cp "$script_dir/uboot-marble-handoff-trace.h" arch/arm/lib/
    python3 - <<'PY'
from pathlib import Path


def replace_once(text, old, new):
    if text.count(old) != 1:
        raise SystemExit(f"Unexpected pinned U-Boot source: {old!r}")
    return text.replace(old, new)


gadget = Path("drivers/usb/gadget/f_fastboot.c")
text = replace_once(
    gadget.read_text(),
    "static void do_exit_on_complete(struct usb_ep *ep, struct usb_request *req)\n"
    "{\n\tg_dnl_trigger_detach();\n}",
    "static void do_exit_on_complete(struct usb_ep *ep, struct usb_request *req)\n"
    "{\n\tif (!req->status)\n\t\tenv_set(\"marble_fastboot_continued\", \"yes\");\n"
    "\tg_dnl_trigger_detach();\n}",
)
# A host boot command must never satisfy the explicit continue gate.
gadget.write_text(replace_once(
    text,
    "\tfastboot_boot();\n\tdo_exit_on_complete(ep, req);",
    "\tfastboot_boot();\n\tg_dnl_trigger_detach();",
))

bootm = Path("arch/arm/lib/bootm.c")
text = bootm.read_text()
marker = "/* Subcommand: GO */\n#ifdef CONFIG_ARM64\n"
start = text.index(marker) + len(marker)
stop = text.index("#else\nstatic __maybe_unused bool boot_jump_via_optee", start)
body = text[start:stop]
for old, new in (
    ("\tvoid (*kernel_entry)", "\tbool trace = marble_trace_fb_present(images->ft_addr);\n\tvoid (*kernel_entry)"),
    ("\tbootm_final(flag);\n\tcleanup_before_linux();",
     "\tprintf(\"marble_uboot_handoff=trace|screen=%s|entry=%lx|fdt=%p\\n\",\n"
     "\t       trace ? \"marble-simplefb\" : \"unavailable\", images->ep, images->ft_addr);\n"
     "\tmarble_trace_stage(trace, 1);\n\tbootm_final(flag);\n"
     "\tmarble_trace_stage(trace, 2);\n\tcleanup_before_linux();\n\tmarble_trace_stage(trace, 3);"),
    ("\t\tupdate_os_arch_secondary_cores(images->os.arch);",
     "\t\tupdate_os_arch_secondary_cores(images->os.arch);\n\t\tmarble_trace_stage(trace, 4);"),
):
    body = replace_once(body, old, new)
bootm.write_text(text[:start] + '#include "uboot-marble-handoff-trace.h"\n' + body + text[stop:])
PY
fi

export SOURCE_DATE_EPOCH=1796860800
if ! (
    scripts/kconfig/merge_config.sh configs/qcom_defconfig \
        board/qualcomm/qcom-phone.config board/qualcomm/xiaomi-marble.config &&
    scripts/config --disable FASTBOOT_FLASH --disable FASTBOOT_OEM_RUN \
        --disable USB_FUNCTION_ACM --disable CMD_USB_MASS_STORAGE \
        --disable CMD_SAVEENV --disable CMD_ERASEENV --disable BOOT_RETRY &&
    if [[ $mode = ufs-fit ]]; then
        scripts/config --enable CMD_EXT4 --enable CMD_FS_GENERIC --enable CMD_FS_UUID \
            --enable LIB_UUID --enable CMD_HASH --enable HASH_VERIFY --enable SHA256 \
            --enable CMD_ITEST --disable CMD_EXT4_WRITE
    fi &&
    make olddefconfig && make -j"$jobs"
) > "$bundle/build.log" 2>&1; then
    tail -90 "$bundle/build.log" >&2
    exit 1
fi

for setting in CONFIG_ENV_IS_NOWHERE=y CONFIG_ANDROID_BOOT_IMAGE=y \
               CONFIG_ANDROID_BOOT_IMAGE_IGNORE_BLOB_ADDR=y CONFIG_FASTBOOT_BUF_SIZE=0x7000000 \
               CONFIG_SYS_BOOTM_LEN=0x8000000 CONFIG_USB_FUNCTION_FASTBOOT=y CONFIG_GZIP=y \
               CONFIG_QCOM_PREFER_PREVBL_MEMORY=y CONFIG_ARCH_FIXUP_FDT_MEMORY=y \
               CONFIG_CONSOLE_RECORD=y CONFIG_FASTBOOT_CMD_OEM_CONSOLE=y CONFIG_CMD_ABOOTIMG=y \
               CONFIG_CMD_SETEXPR=y; do
    grep -Fxq "$setting" .config
done
if grep -Eq '^CONFIG_(FASTBOOT_FLASH|FASTBOOT_OEM_RUN|USB_FUNCTION_ACM|CMD_USB_MASS_STORAGE|CMD_SAVEENV|CMD_ERASEENV|BOOT_RETRY)=y$' .config; then
    printf '%s\n' 'Unexpected storage, alternate gadget, or retry command in U-Boot configuration' >&2
    exit 1
fi
if [[ $mode = ufs-fit ]]; then
    for setting in CMD_EXT4 FS_EXT4 CMD_FS_GENERIC CMD_FS_UUID LIB_UUID CMD_HASH HASH_VERIFY SHA256 CMD_ITEST; do
        grep -Fxq "CONFIG_$setting=y" .config
    done
    grep -Fxq '# CONFIG_CMD_EXT4_WRITE is not set' .config
fi

dtb=$tree/dts/upstream/src/arm64/qcom/sm8475-xiaomi-marble.dtb
gzip -n -9 -c u-boot.bin > "$work/u-boot.gz"
cat "$work/u-boot.gz" "$dtb" > "$work/abl-kernel-payload"
boot=$bundle/$filename
python3 "$mkbootimg" --header_version 4 --pagesize 4096 --os_version 16.0.0 \
    --os_patch_level 2026-08 --kernel "$work/abl-kernel-payload" -o "$boot"
python3 - "$boot" "$tree/u-boot.bin" "$dtb" "$mode" "$transport_bytes" "$capsule" > "$bundle/layout.log" <<'PY'
import hashlib
from pathlib import Path
import struct
import sys
import zlib

boot, binary, dtb = (Path(arg).read_bytes() for arg in sys.argv[1:4])
mode = sys.argv[4]
size, ramdisk, _, header_size = struct.unpack_from("<4I", boot, 8)
version, = struct.unpack_from("<I", boot, 40)
signature, = struct.unpack_from("<I", boot, 1580)
if boot[:8] != b"ANDROID!" or (version, header_size, ramdisk, signature) != (4, 1584, 0, 0):
    raise SystemExit("unexpected ABL boot header")
payload = boot[4096:4096 + size]
decoder = zlib.decompressobj(31)
if decoder.decompress(payload) != binary or not decoder.eof or decoder.unused_data != dtb:
    raise SystemExit("ABL payload does not contain the compiled U-Boot gzip and exact board DTB")
if mode != "ufs-fit" and b"bootdelay=-2\x00" not in binary:
    raise SystemExit("auto-Fastboot command is absent from the compiled U-Boot environment")
if mode == "ufs-fit":
    capsule = Path(sys.argv[6])
    fields = dict(row.split("=", 1) for row in (capsule / "SOURCE").read_text().splitlines())
    for entry in (
        b'bootdelay=0\x00',
        b'bootcmd=setenv bootcmd run marble_menu; bootmenu 5\x00',
        b'fsuuid scsi 0:$marble_userdata marble_uuid',
        b'test "$kernel_addr_r" = a76400000',
        b'bootmenu_1=Sailfish OS V9 (slot B)=run marble_boot_v9\x00',
        fields["fit_path"].encode(),
        fields["fit_sha256"].encode(),
        fields["userdata_uuid"].encode(),
    ):
        if entry not in binary:
            raise SystemExit("verified UFS capsule command is missing from U-Boot")
elif mode == "post-usb":
    if not all(entry in binary for entry in (
        b'run marble_boot_after_usb',
        b'test "$marble_fastboot_continued" = yes && test "$filesize" = "$marble_expected_fit_size"',
        f"marble_expected_fit_size={int(sys.argv[5], 0):x}\x00".encode(),
        b'marble_uboot_handoff=usb-unregistered',
        b'marble_uboot_handoff=trace|screen=',
    )):
        raise SystemExit("Post-USB staging gate or framebuffer trace is absent from U-Boot")
elif mode == "fit":
    if not all(entry in binary for entry in (
        b'test "$kernel_addr_r" = a76400000',
        b'setexpr marble_fit_addr $fastboot_addr_r + 1000; bootm $marble_fit_addr',
    )):
        raise SystemExit("FIT envelope offset and verified address guard are absent from U-Boot")
elif mode == "diagnose-load":
    if b"bootm loados && bootm ramdisk && bootm prep" not in binary or b"marble_uboot_diag=prepared-no-jump" not in binary:
        raise SystemExit("no-jump load diagnostic is absent from the compiled U-Boot environment")
elif mode == "diagnose":
    if b"bootm start $fastboot_addr_r" not in binary or b"marble_uboot_diag=reentering-fastboot\x00" not in binary:
        raise SystemExit("no-jump diagnostic is absent from the compiled U-Boot environment")
elif not all(entry in binary for entry in (
    b"bootcmd=fastboot -l $fastboot_addr_r usb 0; reset\x00",
    b"fastboot_bootcmd=if abootimg addr $fastboot_addr_r; then bootm $fastboot_addr_r; fi\x00",
)):
    raise SystemExit("auto-Fastboot and Android image address commands are required in U-Boot")
if dtb[:4] != b"\xd0\r\xfe\xed" or struct.unpack_from(">I", dtb, 4)[0] != len(dtb):
    raise SystemExit("invalid appended U-Boot DTB")
print(f"format=android-v4|page=4096|header_bytes={header_size}|image_bytes={len(boot)}")
print(f"u_boot_gzip|offset=0x1000|size={size - len(dtb)}|uncompressed_bytes={len(binary)}")
print(f"u_boot_dtb|offset=0x{4096 + size - len(dtb):x}|size={len(dtb)}|sha256={hashlib.sha256(dtb).hexdigest()}")
PY
cp .config "$bundle/config"
printf 'uboot_revision=%s\narchive_sha256=%s\nmode=%s\n' "$commit" "$archive_sha" "$mode" > "$bundle/SOURCE"
if [[ $mode == post-usb ]]; then
    printf 'fit_transport_bytes=%d\n' "$((16#$transport_hex))" >> "$bundle/SOURCE"
fi
if [[ $mode = ufs-fit ]]; then
    printf 'capsule_manifest_sha256=%s\n' "$(sha256sum "$capsule/SHA256SUMS" | awk '{print $1}')" >> "$bundle/SOURCE"
    grep -E '^(fit_sha256|fit_bytes|userdata_uuid|sidecar_uuid|runtime_mode|boot_default)=' "$capsule/SOURCE" >> "$bundle/SOURCE"
    if grep -Fxq 'v9_handoff_fdt=current-abl' "$capsule/SOURCE"; then
        printf 'abl_fdt_export_sha256=%s\n' "$(sha256sum "$script_dir/uboot-marble-abl-fdt.h" | awk '{print $1}')" >> "$bundle/SOURCE"
    fi
fi
(cd "$bundle" && sha256sum "${boot##*/}" SOURCE config layout.log > SHA256SUMS)
mv "$bundle" "$output"
cat "$output/layout.log"
