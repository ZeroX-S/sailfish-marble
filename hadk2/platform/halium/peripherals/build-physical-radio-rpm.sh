#!/bin/bash
export COPYFILE_DISABLE=1
set -euo pipefail
export LC_ALL=C

if [[ $# != 4 || $(uname -s) != Linux ]]; then
    printf 'Usage (Linux): %s TYPEC_PAYLOAD WLAN_PAYLOAD KERNEL_BUNDLE NEW_OUTPUT_DIRECTORY\n' "$0" >&2
    exit 2
fi
typec=$(cd -- "$1" && pwd -P)
wlan=$(cd -- "$2" && pwd -P)
kernel=$(cd -- "$3" && pwd -P)
parent=$(cd -- "$(dirname -- "$4")" && pwd -P)
output=$parent/$(basename -- "$4")
[[ ! -e $output && ! -L $output ]]
source=$(cd -- "$(dirname -- "$0")" && pwd -P)
mainline=$(cd -- "$source/../../mainline" && pwd -P)
spec=$source/../rpm/adaptation-marble-halium-physical-radio.spec
[[ $(cat "$kernel/kernel.release") == 7.2.8 ]]
(cd "$kernel"; sha256sum -c --quiet --strict SHA256SUMS)
(cd "$typec/adsp"; sha256sum -c --quiet --strict ADSP-SHA256SUMS)
(cd "$typec/modules"; sha256sum -c --quiet --strict SHA256SUMS)
(cd "$wlan"; sha256sum -c --quiet --strict SHA256SUMS)

work=$(mktemp -d -- "$parent/.marble-physical-radio.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
name=$(rpmspec -q --srpm --qf '%{name}' "$spec")
version=$(rpmspec -q --srpm --qf '%{version}' "$spec")
package=$name-$version
payload=$work/$package
mkdir -p "$work"/{rpmbuild/{BUILD,BUILDROOT,RPMS,SOURCES,SPECS,SRPMS},bundle} "$payload"

copy_kernel_modules()
{
    local target=$1 module filename path destination
    local -a matches
    while IFS= read -r module; do
        filename=${module##*/}
        [[ $filename =~ ^[[:alnum:]_-]+\.ko$ && -f $target/$module ]]
        destination=$(realpath "$target/$module")
        [[ $destination == "$target/"* && ! -L $target/$module ]]
        mapfile -t matches < <(find "$kernel/lib/modules/7.2.8/kernel" -type f -name "$filename.zst")
        [[ ${#matches[@]} == 1 ]]
        path=${matches[0]}
        zstd -dc -- "$path" > "$destination"
        printf '%s  /usr/%s\n' "$(sha256sum "$path" | cut -d ' ' -f 1)" "${path#"$kernel/"}"
    done
}

typec_data=$work/typec
wlan_data=$work/wlan
# Reuse the checked firmware and load lists with the modules from this kernel build.
mkdir "$typec_data" "$wlan_data"
cp -a -- "$typec"/{adsp,modules} "$typec_data/"
cp -a -- "$wlan"/{firmware.list,pcie.modules,wifi.modules,firmware,modules} "$wlan_data/"
copy_kernel_modules "$typec_data/modules" < "$typec_data/modules/modules.load" > "$payload/typec-modules.sha256"
cat "$wlan_data/pcie.modules" "$wlan_data/wifi.modules" |
    copy_kernel_modules "$wlan_data" > "$payload/wlan-modules.sha256"
[[ -s $payload/typec-modules.sha256 && -s $payload/wlan-modules.sha256 ]]
(
    cd "$typec_data/modules"
    find . -type f ! -name SHA256SUMS -print0 | sort -z | xargs -0 sha256sum > "$work/typec-sha256"
    mv -- "$work/typec-sha256" SHA256SUMS
)
tar --exclude='._*' --exclude='.DS_Store' -czf "$payload/typec.tar.gz" -C "$typec_data" adsp modules
(
    cd "$wlan_data"
    find . -type f -print0 | sort -z | xargs -0 sha256sum > "$work/wlan-sha256"
    mv -- "$work/wlan-sha256" SHA256SUMS
    tar --exclude='._*' --exclude='.DS_Store' -czf "$payload/wlan.tar.gz" .
)
(cd "$payload"; sha256sum typec.tar.gz wlan.tar.gz typec-modules.sha256 wlan-modules.sha256 > SHA256SUMS)
cp -- "$source"/{prepare-sidecar-radio.sh,marble-halium-physical-radio@.service} "$payload/"
cp -- "$mainline"/{phone-core-typec.sh,phone-core-wlan.sh} "$payload/"
tar --exclude='._*' --exclude='.DS_Store' -C "$work" -czf "$work/rpmbuild/SOURCES/$package.tar.gz" "$package"
rpmbuild --define "_topdir $work/rpmbuild" --target aarch64 -bb "$spec"
install -m 0644 "$work/rpmbuild/RPMS/aarch64/$package"-*.aarch64.rpm "$work/bundle/"
(cd "$work/bundle"; sha256sum -- *.aarch64.rpm > SHA256SUMS)
mv -T -- "$work/bundle" "$output"
