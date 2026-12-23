#!/usr/bin/env bash
# Build a small diskless Sailfish .26 witness for the Marble mainline kernel.
set -euo pipefail
export LC_ALL=C

[[ $# -eq 4 ]] || {
    printf 'Usage: %s SAILFISH_ROOT KERNEL_BUILD OUTPUT_DIR RUN_ID\n' "$0" >&2
    exit 2
}
here=$(cd -- "$(dirname -- "$0")" && pwd -P)
sailfish=$(realpath "$1")
kernel=$(realpath "$2")
output=$(realpath -m "$3")
run_id=$4
release=$(cat "$kernel/kernel.release")
[[ $release == 7.2.8 && $run_id =~ ^[a-f0-9]{16}$ ]]
[[ ! -e $output && ! -L $output && -r $kernel/lib/modules/$release/modules.dep ]]
grep -Fxq 'VERSION_ID=5.3.0.26' "$sailfish/etc/sailfish-release"

work=$(mktemp -d "$(dirname "$output")/.marble-mainline-initramfs.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
bash "$here/../build-sailfish-ram-root.sh" "$sailfish" "$work/base" native-devtmpfs
root=$work/base/rootfs
bundle=$work/bundle
support=$root/android/marble-initrd
mkdir -p "$bundle" "$support" "$root/lib/modules/$release"
install -m 0755 /bin/busybox "$support/busybox"
for applet in httpd ip reboot udhcpd; do
    "$support/busybox" --list | grep -Fx "$applet" >/dev/null
done
install -m 0755 "$here/../preflight-usb.sh" "$support/usb-witness"
install -m 0755 "$here/../preflight-usb-ecm.sh" "$support/usb-ecm-witness"
printf '%s\n' "$run_id" > "$support/usb-probe-id"

# The port's early USB-C suppliers, plus the combo PHY for this DWC3 and
# the separately probed Goodix controller. UFS and the gadget functions are built in.
modules=(phy-qcom-qmp-usb phy-qcom-qmp-usbc phy-qcom-qmp-combo phy-nxp-ptn3222
         qcom_usb_vbus-regulator nvmem_qcom-spmi-sdam typec typec_ucsi ucsi_glink
         tcpm qcom_pmic_tcpm pmic_glink pmic_glink_altmode fsa4480 nb7vpq904m goodix_ts)
for module in "${modules[@]}"; do
    modprobe --show-depends -d "$kernel" -S "$release" "$module" >> "$work/dependencies"
done
awk '$1 == "insmod" && !seen[$2]++ {print $2}' "$work/dependencies" > "$bundle/modules.load"
while IFS= read -r source; do
    relative=${source#"$kernel/lib/modules/$release/"}
    [[ $relative != "$source" ]]
    target=$root/lib/modules/$release/${relative%.zst}
    mkdir -p "${target%/*}"
    case "$source" in
        *.ko.zst) zstd -dc -- "$source" > "$target" ;;
        *.ko) cp -- "$source" "$target" ;;
        *) printf 'Unexpected module format: %s\n' "$source" >&2; exit 1 ;;
    esac
done < "$bundle/modules.load"
install -m 0644 "$kernel/lib/modules/$release/modules.builtin" "$root/lib/modules/$release/"
install -m 0644 "$kernel/lib/modules/$release/modules.builtin.modinfo" "$root/lib/modules/$release/"
sed -e "s|$kernel/lib/modules/$release/||" -e 's|\.zst$||' \
    "$bundle/modules.load" > "$root/lib/modules/$release/modules.order"
depmod -b "$root" "$release"
printf '%s\n' "${modules[@]}" > "$support/usb-modules.load"

rm -- "$root/init"
install -m 0755 "$here/phone-smoke-init.sh" "$root/init"
install -m 0755 "$here/phone-smoke-report.sh" "$root/bin/verify-sailfish"
# The report emits its own kernel marker, independently of the console.
(
    cd "$root"
    find . -print0 | sort -z | cpio --null -o --format newc --owner 0:0 --quiet
) | gzip -9 > "$bundle/rootfs.cpio.gz"
printf 'run_id=%s\nsailfish_release=5.3.0.26\nkernel_release=%s\n' "$run_id" "$release" > "$bundle/SOURCE"
sed -i "s|$kernel/lib/modules/$release/||g" "$bundle/modules.load"
(cd "$bundle" && sha256sum rootfs.cpio.gz SOURCE modules.load > SHA256SUMS)
mv -T -- "$bundle" "$output"
