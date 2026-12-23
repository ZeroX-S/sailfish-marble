#!/usr/bin/env bash
# Build the small RAM bootstrap for the pinned Sailfish/API32 transfer.
set -euo pipefail
export LC_ALL=C

if [[ $# -lt 5 ]]; then
    printf 'Usage: %s KERNEL_BUILD EARLY_SMOKE_BUNDLE {R5_CPIO_GZ|-} NEW_OUTPUT RUN_ID [--qemu-virtio] [--staged-archive | --staged-sidecar SIDECAR_BUNDLE [--ram-copy]] [--rtc] [--persistent CORE_PAYLOAD] [--development DROPBEARMULTI PUBLIC_KEY [--firmware FIRMWARE_TAR_GZ] [--android-kmsg]]\n' "$0" >&2
    exit 2
fi

fail() { printf 'marble_mainline_halium_stage=blocked|reason=%s\n' "$*" >&2; exit 1; }
here=$(cd -- "$(dirname -- "$0")" && pwd -P)
platform=$(dirname -- "$here")
kernel=$(realpath "$1")
early=$(realpath "$2")
stage=$3
if [[ $stage != - ]]; then stage=$(realpath "$stage"); fi
output_parent=$(cd -- "$(dirname -- "$4")" && pwd -P) || fail missing-output-parent
output=$output_parent/$(basename -- "$4")
run=$5
shift 5
profile=physical
if [[ ${1:-} == --qemu-virtio ]]; then
    profile=qemu-virtio
    shift
fi
archive_source=usb
sidecar_storage=userdata
case ${1:-} in
    --staged-archive)
        archive_source=userdata
        shift
        ;;
    --staged-sidecar)
        [[ $# -ge 2 ]] || fail missing-sidecar-bundle
        archive_source=sidecar
        sidecar=$(realpath "$2")
        shift 2
        if [[ ${1:-} == --ram-copy ]]; then
            sidecar_storage=ram-copy
            shift
        fi
        ;;
esac
[[ $stage != - || $archive_source == sidecar ]] || fail archive-file-required
rtc=0
if [[ ${1:-} == --rtc ]]; then
    [[ $profile == physical ]] || fail invalid-rtc-profile
    rtc_node=/soc@0/spmi@c400000/pmic@0/rtc@6100
    rtc_dtb=$kernel/sm8475-xiaomi-marble.dtb
    [[ $(fdtget -t s "$rtc_dtb" "$rtc_node" compatible) == qcom,pmk8350-rtc &&
       $(fdtget -t s "$rtc_dtb" "$rtc_node" status) == okay ]] || fail rtc-disabled-in-device-tree
    rtc_properties=$(fdtget -p "$rtc_dtb" "$rtc_node") || fail rtc-properties
    if grep -Eq '^(allow-set-time|nvmem-cells|nvmem-cell-names|qcom,uefi-rtc-info)$' <<< "$rtc_properties"; then
        fail rtc-writable-clock
    fi
    rtc=1
    shift
fi
persistent=0
persistent_core=
if [[ ${1:-} = --persistent ]]; then
    [[ $# -ge 2 ]] || fail missing-persistent-core-payload
    [[ $profile = physical && $archive_source = sidecar && $sidecar_storage = userdata ]] ||
        fail persistent-writable-phone-root-required
    persistent_core=$(realpath "$2")
    (cd "$persistent_core"; sha256sum -c --quiet --strict SHA256SUMS) || fail persistent-core-integrity
    persistent=1
    shift 2
fi
development=0
firmware=
android_kmsg=0
if [[ $# -gt 0 ]]; then
    [[ $# -ge 3 && $1 == --development ]] || fail invalid-development-profile
    development=1
    dropbear=$(realpath "$2")
    public_key=$(realpath "$3")
    shift 3
    file "$dropbear" | grep -Eq 'ARM aarch64.*statically linked' || fail invalid-dropbear-binary
    [[ $(wc -l < "$public_key") -eq 1 ]] || fail expected-single-public-key
    grep -Eq '^ssh-ed25519 [A-Za-z0-9+/=]+( .*)?$' "$public_key" || fail expected-ed25519-public-key
    ssh-keygen -lf "$public_key" >/dev/null || fail invalid-ssh-public-key
    if [[ ${1:-} == --firmware ]]; then
        [[ $# -ge 2 && $profile == physical ]] || fail invalid-firmware-profile
        firmware=$(realpath "$2")
        firmware_sha=a14e6d754dbd104ad096a3dd95e02ba8362b78971172f07cb7ead38cc2f0f321
        printf '%s  %s\n' "$firmware_sha" "$firmware" | sha256sum -c --quiet - || fail firmware-archive-integrity
        shift 2
    fi
    if [[ $# -gt 0 ]]; then
        [[ $# -eq 1 && $1 == --android-kmsg ]] || fail invalid-development-option
        android_kmsg=1
    fi
fi
[[ $persistent = 0 || $development = 1 ]] || fail persistent-phone-session-target-required
[[ $run =~ ^[0-9a-f]{16}$ ]] || fail invalid-run-id
[[ ! -e $output && ! -L $output ]] || fail output-already-exists
[[ $(uname -s) == Linux && $(uname -m) == aarch64 ]] || fail arm64-linux-builder-required

release=$(cat "$kernel/kernel.release")
[[ $release == 7.2.8 ]] || fail unexpected-kernel-release
if grep -Fxq 'build_mode=halium-camera-build' "$kernel/SOURCE"; then
    grep -Fxq 'camera_hardware=disabled' "$kernel/SOURCE" || fail expected-disabled-camera-hardware
elif grep -Eq '^build_mode=halium-sde-(kgsl(-bt-camera(-tipc)?)?-)?build$' "$kernel/SOURCE"; then
    sde_sha=$(sha256sum "$here/dpu-sde-7.2.8/SHA256SUMS" | awk '{print $1}')
    grep -Fxq "dpu_sde_patch_manifest_sha256=$sde_sha" "$kernel/SOURCE" || fail sde-patch-provenance
    if grep -Eq '^build_mode=halium-sde-kgsl-bt-camera(-tipc)?-build$' "$kernel/SOURCE"; then
        camera_sha=$(sha256sum "$here/camera-7.2.8/SHA256SUMS" | awk '{print $1}')
        grep -Fxq "camera_kernel_manifest_sha256=$camera_sha" "$kernel/SOURCE" || fail camera-patch-provenance
        grep -Fxq 'camera_hardware=disabled' "$kernel/SOURCE" || fail expected-disabled-camera-hardware
    fi
    if grep -Fxq 'build_mode=halium-sde-kgsl-bt-camera-tipc-build' "$kernel/SOURCE"; then
        radio_sha=$(sha256sum "$here/halium-radio-tipc-kconfig.fragment" | awk '{print $1}')
        grep -Fxq "radio_tipc_fragment_sha256=$radio_sha" "$kernel/SOURCE" || fail radio-config-provenance
        grep -Fxq 'CONFIG_TIPC=m' "$kernel/.config" || fail missing-tipc
    fi
else
    grep -Fxq 'build_mode=halium-build' "$kernel/SOURCE" || fail expected-halium-kernel-build
fi
grep -Fxq 'pmaports_revision=c8dafb0aedb685b61387c879c246fc46bc49b98c' "$kernel/SOURCE" || fail wrong-pmaports-revision
(cd "$kernel" && sha256sum -c --quiet SHA256SUMS) || fail kernel-bundle-integrity
for setting in CONFIG_ANDROID_BINDERFS=y CONFIG_USB_CONFIGFS_ECM=y CONFIG_CONFIGFS_FS=y; do
    grep -Fxq "$setting" "$kernel/.config" || fail "missing-$setting"
done
[[ $profile != qemu-virtio ]] || grep -Fxq 'CONFIG_VIRTIO_NET=y' "$kernel/.config" || fail virtio-net-unavailable
(cd "$early" && sha256sum -c --quiet SHA256SUMS) || fail early-bundle-integrity

if [[ $archive_source == sidecar ]]; then
    [[ -f $sidecar/rootfs.ext4 && -f $sidecar/SOURCE ]] || fail missing-sidecar-files
    [[ ! -L $sidecar/rootfs.ext4 && ! -L $sidecar/SOURCE && ! -L $sidecar/SHA256SUMS ]] || fail linked-sidecar-file
    awk 'length($1) != 64 || $1 ~ /[^0-9a-f]/ || substr($0, 65, 2) != "  " {exit 1}
         substr($0, 67) == "SOURCE" {source_count++; next}
         substr($0, 67) == "rootfs.ext4" {image_count++; next}
         {exit 1}
         END {if (source_count != 1 || image_count != 1) exit 1}' "$sidecar/SHA256SUMS" || fail sidecar-manifest
    (cd "$sidecar" && sha256sum -c --strict --quiet SHA256SUMS) || fail sidecar-integrity
    grep -Fxq format=ext4 "$sidecar/SOURCE" && grep -Fxq label=marble-mainline "$sidecar/SOURCE" || fail sidecar-format
    sidecar_uuid=$(sed -n 's/^uuid=//p' "$sidecar/SOURCE")
    sidecar_bytes=$(sed -n 's/^image_bytes=//p' "$sidecar/SOURCE")
    sidecar_android_sha=$(sed -n 's/^android_manifest_sha256=//p' "$sidecar/SOURCE")
    [[ $sidecar_uuid =~ ^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$ &&
        $sidecar_bytes == "$(stat -c %s "$sidecar/rootfs.ext4")" &&
        $sidecar_android_sha =~ ^[0-9a-f]{64}$ ]] || fail sidecar-identity
    [[ $(blkid -p -s UUID -o value "$sidecar/rootfs.ext4") == "$sidecar_uuid" &&
        $(blkid -p -s TYPE -o value "$sidecar/rootfs.ext4") == ext4 &&
        $(blkid -p -s LABEL -o value "$sidecar/rootfs.ext4") == marble-mainline ]] || fail sidecar-filesystem
fi

archives="$here/phone-halium-archives.txt"
if [[ $stage == - ]]; then
    r5_sha=$(sed -n 's/^archive_sha256=//p' "$sidecar/SOURCE")
    stage_bytes=$(awk -v digest="$r5_sha" '
        $1 == "#" && $2 == "archive_bytes" && $3 == digest && NF == 4 && $4 ~ /^[1-9][0-9]*$/ {
            bytes = $4
            matches++
        }
        END { if (matches != 1) exit 1; print bytes }
    ' "$archives") || fail missing-staged-archive-size
else
    r5_sha=$(sha256sum "$stage" | cut -d ' ' -f 1)
    stage_bytes=$(stat -c %s "$stage")
fi
[[ $r5_sha =~ ^[0-9a-f]{64}$ ]] || fail r5-archive-digest
awk -v digest="$r5_sha" '$1 == digest { matches++ } END { exit matches != 1 }' \
    "$archives" || fail r5-archive-integrity
mib=$((1024 * 1024))
((stage_bytes > 0 && stage_bytes <= 2560 * mib)) || fail invalid-stage-size
if [[ $archive_source == sidecar ]]; then
    grep -Fxq "archive_sha256=$r5_sha" "$sidecar/SOURCE" || fail sidecar-archive-mismatch
    download_mib=0
    stage_mib=0
else
    expanded_bytes=$(gzip -dc "$stage" | wc -c)
    ((expanded_bytes > 0 && expanded_bytes <= 5120 * mib)) || fail invalid-stage-size
    download_mib=$(((stage_bytes + mib - 1) / mib + 2))
    stage_mib=$(((expanded_bytes + mib - 1) / mib + 192))
    if [[ $archive_source == userdata ]]; then download_mib=0; fi
fi

work=$(mktemp -d "${output%/*}/.marble-phone-halium.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
root=$work/root
bundle=$work/bundle
mkdir "$root" "$bundle"
(cd "$root" && gzip -dc "$early/rootfs.cpio.gz" | cpio --extract --make-directories --no-absolute-filenames --quiet)
grep -Fxq 'ID=sailfishos' "$root/etc/sailfish-release" || fail invalid-early-sailfish-root
grep -Fxq 'VERSION_ID=5.3.0.26' "$root/etc/sailfish-release" || fail unexpected-early-sailfish-release
[[ -x $root/usr/lib/systemd/systemd && ! -e $root/etc/fstab ]] || fail invalid-early-systemd-root

support=$root/android/marble-initrd
[[ -x $support/busybox && -f $support/usb-probe-id ]] || fail missing-early-usb-support
file "$support/busybox" | grep -Eq 'ARM aarch64.*statically linked' || fail invalid-early-busybox
for applet in cpio httpd insmod ip mount readlink reboot sha256sum switch_root timeout udhcpd wget; do
    "$support/busybox" --list | grep -Fx "$applet" >/dev/null || fail "missing-busybox-$applet"
done
if [[ $archive_source == sidecar ]]; then
    for applet in halt od poweroff sync umount; do
        "$support/busybox" --list | grep -Fx "$applet" >/dev/null || fail "missing-busybox-$applet"
    done
    printf '%s %s %s\n' "$sidecar_uuid" "$sidecar_bytes" "$sidecar_android_sha" > "$support/sidecar.meta"
    if [[ $sidecar_storage == ram-copy ]]; then
        for applet in blockdev dd; do
            "$support/busybox" --list | grep -Fx "$applet" >/dev/null || fail "missing-busybox-$applet"
        done
        printf '%s\n' "$sidecar_storage" > "$support/sidecar.storage"
    fi
    install -m 0755 "$platform/halium/phone/sidecar-shutdown.sh" "$support/sidecar-shutdown"
fi
rm -- "$root/init" "$support/usb-modules.load"
rm -rf -- "$root/lib/modules"
install -m 0755 "$here/phone-halium-init.sh" "$root/init"
install -m 0755 "$platform/preflight-usb.sh" "$support/usb-witness"
install -m 0755 "$platform/preflight-usb-ecm.sh" "$support/usb-ecm-witness"
install -m 0755 "$platform/halium/phone/stage.sh" "$support/stage"
install -m 0755 "$here/phone-halium-witness.sh" "$support/runtime-witness"
if [[ $development == 1 ]]; then
    debug=$support/debug
    mkdir -p "$debug/kernel-modules"
    install -m 0755 "$here/phone-halium-development-init.sh" "$support/runtime-init"
    install -m 0755 "$here/phone-halium-development-diagnostics.sh" "$debug/development-diagnostics"
    if [[ -f $here/phone-halium-rescue-ssh.sh && -f $here/phone-halium-rescue-command.sh ]]; then
        for applet in nsenter unshare; do
            "$support/busybox" --list | grep -Fx "$applet" >/dev/null || fail "missing-busybox-$applet"
        done
        install -m 0755 "$here/phone-halium-rescue-ssh.sh" "$debug/rescue-ssh"
        install -m 0755 "$here/phone-halium-rescue-command.sh" "$debug/rescue-command"
    fi
    install -m 0755 "$here/phone-halium-audio-group.sh" "$debug/audio-group"
    install -m 0755 "$platform/halium/phone/runtime-init.sh" "$debug/runtime-init"
    install -m 0755 "$platform/halium/sparse/usr/bin/droid/marble-halium-mount.sh" "$debug/halium-mount"
    install -m 0755 "$platform/netboot-native-ssh.sh" "$debug/serve-ssh"
    install -m 0755 "$dropbear" "$debug/dropbearmulti"
    install -m 0644 "$public_key" "$debug/authorized-key"
    if [[ $android_kmsg == 1 ]]; then touch "$debug/capture-android-kmsg"; fi
    if grep -Fxq 'build_mode=halium-sde-kgsl-bt-camera-tipc-build' "$kernel/SOURCE"; then
        touch "$debug/require-matching-wlan-module"
    fi
    cp -a -- "$kernel/lib/modules/$release" "$debug/kernel-modules/"
    (cd "$debug/kernel-modules" && find . -type f -print0 | sort -z | xargs -0 sha256sum) > "$bundle/development-modules.sha256"
    if [[ -n $firmware ]]; then
        mkdir "$work/firmware"
        tar -xzf "$firmware" -C "$work/firmware"
        cp -a -- "$work/firmware/lib/firmware" "$debug/firmware"
        cp -a -- "$work/firmware/lib/firmware" "$root/lib/"
        (cd "$debug/firmware" && find . -type f -print0 | sort -z | xargs -0 sha256sum) > "$bundle/development-firmware.sha256"
        install -m 0644 "$bundle/development-firmware.sha256" "$debug/firmware/SHA256SUMS"
    fi
else
    install -m 0755 "$platform/halium/phone/runtime-init.sh" "$support/runtime-init"
fi
printf '%s\n' "$run" > "$support/usb-probe-id"
printf '%s\n' "$profile" > "$support/stage.profile"
printf '%s\n' "$archive_source" > "$support/stage.source"
if [[ $persistent = 1 ]]; then touch "$support/persistent-boot"; fi
if [[ $persistent = 1 ]]; then
    expected=$'adaptation-marble-halium-hwc2-session\nadaptation-marble-halium-mtp\nadaptation-marble-halium-physical-radio\nadaptation-marble-halium-wlan-station\nadaptation-marble-halium-wlan-uplink\nmtdev\nqt5-plugin-generic-evdev'
    [[ $(rpm -qp --qf '%{NAME}\n' "$persistent_core"/rpm/*.rpm | sort) = "$expected" ]] ||
        fail persistent-core-packages
    installed=$work/persistent-core
    mkdir "$installed"
    for rpm in "$persistent_core"/rpm/*.rpm; do
        (cd "$installed"; rpm2cpio "$rpm" | cpio --quiet --no-absolute-filenames -idm)
    done
    (
        cd "$installed"
        find . -type f -print0 | sort -z | xargs -0 sha256sum | sed 's@  \./@  /@'
        for component in hwc2 wlan; do
            while read -r hash path; do
                printf '%s  /var/lib/marble-halium/%s/assets/%s\n' "$hash" "$component" "${path#./}"
            done < "$persistent_core/$component.sha256"
        done
    ) > "$debug/persistent-core.sha256"
    (
        cd "$installed"
        find . -type l -printf '%l %p\n' | sed 's@ \./@ /@' | sort
    ) > "$debug/persistent-core-links"
    [[ -s $debug/persistent-core.sha256 && -s $debug/persistent-core-links ]] || fail persistent-core-manifests
    install -m 0755 "$here/phone-halium-persistent-core.sh" "$debug/persistent-core"
fi
printf '%s %s %s %s\n' "$r5_sha" "$stage_bytes" "$download_mib" "$stage_mib" > "$support/stage.meta"

# Resolve overlays and the file-backed Android images before the stage. Only the
# exact image's module tree may supply the USB-C dependency closure.
modules=(overlay erofs loop)
if [[ $rtc == 1 ]]; then modules+=(rtc-pm8xxx); fi
if [[ $archive_source != usb ]]; then
    modules+=(ext4)
    if [[ $profile == qemu-virtio ]]; then modules+=(virtio_blk); fi
fi
if [[ $profile == physical ]]; then
    modules+=(phy-qcom-qmp-usb phy-qcom-qmp-usbc phy-qcom-qmp-combo phy-nxp-ptn3222
             qcom_usb_vbus-regulator nvmem_qcom-spmi-sdam typec typec_ucsi ucsi_glink
             tcpm qcom_pmic_tcpm pmic_glink pmic_glink_altmode fsa4480 nb7vpq904m goodix_ts
             socinfo)
fi
if grep -Fxq 'build_mode=halium-sde-kgsl-bt-camera-tipc-build' "$kernel/SOURCE"; then
    [[ $profile == physical && $development == 1 ]] || fail physical-tipc-development-required
    modules+=(msm_kgsl evdev veth nf_tables nf_nat nft_chain_nat nft_masq nft_ct)
    # The installed Bluetooth service owns its module lifetime in persistent
    # sessions. Preloading them here would violate its existing-state guard.
    if [[ -z $persistent_core ]]; then
        modules+=(ecc ecdh_generic bluetooth rfcomm bnep hci_vhci)
    fi
fi
module_path=$kernel/lib/modules/$release
for module in "${modules[@]}"; do
    modprobe --show-depends -d "$kernel" -S "$release" "$module" >> "$work/dependencies" || fail "unresolved-module-$module"
done
awk '$1 == "insmod" && !seen[$2]++ { print $2 }' "$work/dependencies" > "$work/module-paths"
[[ -s $work/module-paths ]] || fail empty-module-closure
mkdir "$support/modules"
while IFS= read -r source; do
    [[ $source == "$module_path/"* && -f $source && ! -L $source ]] || fail unexpected-module-path
    relative=${source#"$module_path/"}
    name=${relative##*/}
    name=${name%.zst}
    [[ $name == *.ko && ! -e $support/modules/$name ]] || fail "unexpected-module-$name"
    case "$source" in
        *.ko.zst) zstd -dc -- "$source" > "$support/modules/$name" ;;
        *.ko) install -m 0644 "$source" "$support/modules/$name" ;;
        *) fail "unsupported-module-$name" ;;
    esac
    [[ $(modinfo -F vermagic "$support/modules/$name") == "$release "* ]] || fail "module-abi-$name"
    printf '%s\n' "$name" >> "$support/modules.load"
    printf '%s\n' "$relative" >> "$bundle/modules.load"
done < "$work/module-paths"
(cd "$support" && sha256sum modules/*.ko > "$bundle/module-payload.sha256")

(
    cd "$root"
    find . -print0 | sort -z | cpio --null --quiet -o --format=newc --owner=0:0
) | gzip -n -9 > "$bundle/rootfs.cpio.gz"
kernel_sha=$(sha256sum "$kernel/Image" | cut -d ' ' -f 1)
dtb_sha=$(sha256sum "$kernel/sm8475-xiaomi-marble.dtb" | cut -d ' ' -f 1)
printf 'run_id=%s\nprofile=%s\nsailfish_release=5.3.0.26\nandroid_api=32\nkernel_release=%s\nkernel_image_sha256=%s\nkernel_dtb_sha256=%s\narchive_sha256=%s\narchive_bytes=%s\nrequired_ram_mib=%s\n' \
    "$run" "$profile" "$release" "$kernel_sha" "$dtb_sha" "$r5_sha" "$stage_bytes" "$((download_mib + stage_mib + 512))" > "$bundle/SOURCE"
printf 'archive_source=%s\n' "$archive_source" >> "$bundle/SOURCE"
if [[ $persistent = 1 ]]; then
    printf '%s\n' 'runtime_mode=persistent' >> "$bundle/SOURCE"
    printf 'persistent_core_payload_sha256=%s\n' "$(sha256sum "$persistent_core/SHA256SUMS" | cut -d ' ' -f 1)" >> "$bundle/SOURCE"
    printf 'persistent_core_manifest_sha256=%s\n' "$(sha256sum "$debug/persistent-core.sha256" | cut -d ' ' -f 1)" >> "$bundle/SOURCE"
fi
if [[ $archive_source == sidecar ]]; then
    printf 'sidecar_uuid=%s\nsidecar_bytes=%s\nsidecar_android_manifest_sha256=%s\n' \
        "$sidecar_uuid" "$sidecar_bytes" "$sidecar_android_sha" >> "$bundle/SOURCE"
    if [[ $sidecar_storage == ram-copy ]]; then
        printf 'sidecar_storage=%s\n' "$sidecar_storage" >> "$bundle/SOURCE"
    fi
fi
if [[ $rtc == 1 ]]; then printf 'rtc=read-at-boot\n' >> "$bundle/SOURCE"; fi
manifest_files=(rootfs.cpio.gz SOURCE modules.load module-payload.sha256)
if [[ $development == 1 ]]; then
    {
        printf 'development=usb-key-only\n'
        printf 'ssh_key_fingerprint=%s\n' "$(ssh-keygen -lf "$public_key" | awk '{print $2}')"
        printf 'dropbear_sha256=%s\n' "$(sha256sum "$dropbear" | cut -d ' ' -f 1)"
        if [[ -f $debug/rescue-ssh ]]; then printf '%s\n' 'rescue_ssh=usb-key-only-port-2223'; fi
    } >> "$bundle/SOURCE"
    manifest_files+=(development-modules.sha256)
fi
if [[ -n $firmware ]]; then
    printf 'firmware_archive_sha256=%s\n' "$firmware_sha" >> "$bundle/SOURCE"
    manifest_files+=(development-firmware.sha256)
fi
if [[ $android_kmsg == 1 ]]; then printf 'android_kmsg=ram-file\n' >> "$bundle/SOURCE"; fi
(cd "$bundle" && sha256sum "${manifest_files[@]}" > SHA256SUMS && sha256sum -c --quiet SHA256SUMS)
[[ ! -e $output && ! -L $output ]] || fail output-already-exists
mv -T -- "$bundle" "$output"
printf 'marble_mainline_halium_stage=ready|profile=%s|output=%s\n' "$profile" "$output"
