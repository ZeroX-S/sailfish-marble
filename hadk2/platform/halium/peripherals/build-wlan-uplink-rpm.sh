#!/bin/bash
export COPYFILE_DISABLE=1
set -euo pipefail
export LC_ALL=C

if [[ $# -lt 2 || $# -gt 3 || $(uname -s) != Linux ]]; then
    printf 'Usage (Linux): %s VERIFIED_ROUTE_RUNTIME NEW_OUTPUT_DIRECTORY [KERNEL_BUILD]\n' "$0" >&2
    exit 2
fi
source=$(cd -- "$(dirname -- "$0")" && pwd -P)
assets=$(realpath -e -- "$1")
spec=$source/../rpm/adaptation-marble-halium-wlan-uplink.spec
manifest=$source/wlan-assets.sha256
kernel=
if [[ $# == 3 ]]; then
    kernel=$(realpath -e -- "$3")
    (cd "$kernel"; sha256sum -c --quiet --strict SHA256SUMS)
    [[ $(cat "$kernel/kernel.release") = 7.2.8 ]]
    grep -Eq '^build_mode=halium-sde-kgsl(-bt-camera(-tipc)?)?-build$' "$kernel/SOURCE"
fi
parent=$(cd -- "$(dirname -- "$2")" && pwd -P)
output=$parent/$(basename -- "$2")
[[ ! -e $output && ! -L $output ]]

work=$(mktemp -d -- "$parent/.marble-wlan-uplink.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
name=$(rpmspec -q --srpm --qf '%{name}' "$spec")
version=$(rpmspec -q --srpm --qf '%{version}' "$spec")
package=$name-$version
mkdir -p "$work"/{rpmbuild/{BUILD,BUILDROOT,RPMS,SOURCES,SPECS,SRPMS},bundle,assets} "$work/$package"
while read -r _ file; do
    [[ -f $assets/$file && ! -L $assets/$file ]]
    mode=0644
    case "$file" in tools/nft|tools/loader) mode=0755 ;; esac
    install -D -m "$mode" -- "$assets/$file" "$work/assets/$file"
done < "$manifest"
if [[ -n $kernel ]]; then
    awk '$2 !~ /^kernel\//' "$manifest" > "$work/tools.sha256"
    (cd "$work/assets"; sha256sum -c --strict "$work/tools.sha256")
else
    (cd "$work/assets"; sha256sum -c --strict "$manifest")
fi
if [[ -n $kernel ]]; then
    for module in nf_nat nf_tables nft_chain_nat nft_ct nft_masq veth; do
        path=$(modinfo -b "$kernel" -k 7.2.8 -n "$module")
        [[ $path = "$kernel/lib/modules/7.2.8/"* && -f $path && ! -L $path ]]
        case "$path" in
            *.ko.zst) zstd -dc -- "$path" > "$work/assets/kernel/$module.ko" ;;
            *.ko) cp -- "$path" "$work/assets/kernel/$module.ko" ;;
            *) exit 1 ;;
        esac
        [[ $(modinfo -F vermagic "$work/assets/kernel/$module.ko") = '7.2.8 '* ]]
    done
    while read -r _ file; do
        (cd "$work/assets"; sha256sum -- "$file")
    done < "$manifest" > "$work/wlan-assets.sha256"
    manifest=$work/wlan-assets.sha256
fi
tar --exclude='._*' --exclude='.DS_Store' -C "$work/assets" -czf "$work/bundle/marble-wlan-assets.tar.gz" .
cp -- "$manifest" "$work/$package/wlan-assets.sha256"
cp -- "$manifest" "$work/bundle/wlan-assets.sha256"
cp -- "$source/marble-halium-wlan-uplink.service" "$work/$package/"
cp -- "$source"/../../mainline/phone-halium-wlan-{client,uplink}.sh "$work/$package/"
tar --exclude='._*' --exclude='.DS_Store' -C "$work" -czf "$work/rpmbuild/SOURCES/$package.tar.gz" "$package"
rpmbuild --define "_topdir $work/rpmbuild" --target noarch -bb "$spec"
install -m 0644 "$work/rpmbuild/RPMS/noarch/$package"-*.noarch.rpm "$work/bundle/"
(cd "$work/bundle" && sha256sum -- *.noarch.rpm marble-wlan-assets.tar.gz wlan-assets.sha256 > SHA256SUMS)
mv -T -- "$work/bundle" "$output"
