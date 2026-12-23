#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C

source_dir=$(cd -- "$(dirname -- "$0")" && pwd -P)
platform=$(cd -- "$source_dir/../.." && pwd -P)
[[ $# -eq 6 || $# -eq 7 || $# -eq 9 ]] || {
    printf 'Usage: %s V9_IMAGE HISTORICAL_RAMDISK EARLY_SAILFISH_CPIO_GZ MKBOOTIMG NEW_OUTPUT RUN_ID [STAGE_CPIO_GZ [DROPBEAR_MULTI SSH_PUBLIC_KEY]]\n' "$0" >&2
    exit 2
}
kernel=$(realpath "$1")
historical=$(realpath "$2")
userspace=$(realpath "$3")
mkbootimg=$(realpath "$4")
output=$(cd -- "$(dirname -- "$5")" && pwd -P)/$(basename -- "$5")
run_id=$6
[[ $run_id =~ ^[0-9a-f]{16}$ && ! -e $output && ! -L $output ]]

printf '%s  %s\n' \
    da49d71e67f5545b70c68d5c4078e7ce674daed33c288e61209fa7f171643d67 "$kernel" \
    74f6da47a2aa7e0c18a7ff885f6e5225c18cfe7ceface4275aa0cc3f127f8431 "$historical" | sha256sum -c -

work=$(mktemp -d "${output%/*}/.marble-bootstrap.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
mkdir "$work/root" "$work/reuse" "$work/bundle"
root=$work/root
bundle=$work/bundle

# This is the diskless shell/systemd root from build-sailfish-ram-root.sh.
# The combined QEMU Halium fixture and full device archives are separate.
[[ $(wc -c < "$userspace") -le $((32 * 1024 * 1024)) ]]
gzip -dc "$userspace" | tar -xf - -C "$root"
grep -Fxq 'ID=sailfishos' "$root/etc/sailfish-release"
release=$(sed -n 's/^VERSION_ID=//p' "$root/etc/sailfish-release")
[[ $release =~ ^[0-9]+(\.[0-9]+){3}$ ]]
[[ $(readlink "$root/etc/systemd/system/default.target") == marble-smoke.target ]]
[[ -x $root/usr/lib/systemd/systemd && ! -e $root/etc/fstab && ! -e $root/android ]]

# Reuse only the exact first-stage transport used by the ff0904702a499113
# witness. This excludes its native display stack and resident handoff.
lz4 -dc "$historical" | tar -xf - -C "$work/reuse" \
    marble-initrd/busybox marble-initrd/usb-modules marble-initrd/usb-modules.load
mkdir "$root/android"
mv "$work/reuse/marble-initrd" "$root/android/"
support=$root/android/marble-initrd
install -m 0755 "$platform/preflight-usb.sh" "$support/usb-witness"
install -m 0755 "$platform/preflight-usb-ecm.sh" "$support/usb-ecm-witness"
printf '%s\n' "$run_id" > "$support/usb-probe-id"

if [[ $# -ge 7 ]]; then
    stage=$(realpath "$7")
    stage_size=$(wc -c < "$stage")
    mib=$((1024 * 1024))
    [[ $stage_size -gt 0 && $stage_size -le $((2560 * mib)) ]]
    expanded_size=$(gzip -dc "$stage" | wc -c)
    [[ $expanded_size -gt 0 && $expanded_size -le $((5120 * mib)) ]]
    stage_sha=$(sha256sum "$stage" | cut -d ' ' -f 1)
    printf '%s %s %s %s\n' "$stage_sha" "$stage_size" \
        "$(((stage_size + mib - 1) / mib + 2))" \
        "$(((expanded_size + mib - 1) / mib + 192))" > "$support/stage.meta"
    install -m 0755 "$source_dir/stage.sh" "$support/stage"
    install -m 0755 "$source_dir/runtime-init.sh" "$support/runtime-init"
    install -m 0755 "$source_dir/../qemu/systemd-witness.sh" "$support/runtime-witness"
fi

if [[ $# -eq 9 ]]; then
    file "$8" | grep -E 'ARM aarch64.*statically linked'
    grep -Eq '^ssh-ed25519 [A-Za-z0-9+/=]+( .*)?$' "$9"
    [[ $(wc -l < "$9") -eq 1 ]]
    ssh-keygen -l -f "$9" >/dev/null
    mkdir "$support/debug"
    install -m 0755 "$8" "$support/debug/dropbearmulti"
    install -m 0644 "$9" "$support/debug/authorized-key"
    install -m 0755 "$platform/netboot-native-ssh.sh" "$support/debug/serve-ssh"
fi

rm -- "$root/init"
install -m 0755 "$source_dir/init.sh" "$root/init"
mkdir "$root/etc/systemd/system/marble-smoke.service.d"
printf '[Service]\nExecStartPost=/init report\n' \
    > "$root/etc/systemd/system/marble-smoke.service.d/90-usb-witness.conf"
(
    cd -- "$root"
    find . -print0 | sort -z | cpio --null --quiet -o --format=newc --owner=0:0
) | lz4 -l -12 - "$bundle/ramdisk.lz4"

python3 "$mkbootimg" --header_version 4 --os_version 15.0.0 --os_patch_level 2025-09 \
    --kernel "$kernel" --ramdisk "$bundle/ramdisk.lz4" \
    --cmdline 'panic=10 systemd.unified_cgroup_hierarchy=1' -o "$bundle/boot.img"
[[ $(wc -c < "$bundle/boot.img") -le $((0x0c000000)) ]]
printf 'run_id=%s\nrelease=%s\nexpected_vendor_boot_sha256=%s\n' "$run_id" "$release" \
    874b4e8d5c73e1db1a5726422a9084d3ee2fb8f1fc1566982f5b40b02d767bc3 > "$bundle/SOURCE"
if [[ $# -ge 7 ]]; then
    printf 'stage_sha256=%s\nstage_bytes=%s\n' "$stage_sha" "$stage_size" >> "$bundle/SOURCE"
fi
if [[ $# -eq 9 ]]; then
    printf 'profile=development-usb-ssh\n' >> "$bundle/SOURCE"
fi
(
    cd -- "$bundle"
    sha256sum boot.img ramdisk.lz4 SOURCE > SHA256SUMS
    sha256sum -c SHA256SUMS
)
[[ ! -e $output && ! -L $output ]]
python3 -c 'import os, sys; os.rename(sys.argv[1], sys.argv[2])' "$bundle" "$output"
