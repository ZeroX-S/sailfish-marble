#!/bin/bash
export COPYFILE_DISABLE=1
set -euo pipefail
export LC_ALL=C

if [[ $# != 4 || $(uname -s):$(uname -m) != Linux:aarch64 ]]; then
    printf 'Usage (ARM64 Linux): %s VERIFIED_MODULE_DIRECTORY BLUEBINDER BLUEBINDER_SHA256 NEW_OUTPUT_DIR\n' "$0" >&2
    exit 2
fi
source=$(cd -- "$(dirname -- "$0")" && pwd -P)
modules=$(realpath -e -- "$1")
bluebinder=$(realpath -e -- "$2")
binder_sha=$3
parent=$(cd -- "$(dirname -- "$4")" && pwd -P)
output=$parent/$(basename -- "$4")
[[ ! -e $output && ! -L $output && $binder_sha =~ ^[a-f0-9]{64}$ ]]
printf '%s  %s\n' "$binder_sha" "$bluebinder" | sha256sum -c -
(cd "$modules"; sha256sum -c --strict SHA256SUMS)

work=$(mktemp -d -- "$parent/.marble-bluetooth.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
spec=$source/../rpm/adaptation-marble-halium-bluetooth.spec
name=$(rpmspec -q --srpm --qf '%{name}' "$spec")
version=$(rpmspec -q --srpm --qf '%{version}' "$spec")
contents=$work/$name-$version
assets=$contents/assets
mkdir -p "$work"/{rpmbuild/{BUILD,BUILDROOT,RPMS,SOURCES,SPECS,SRPMS},out} "$assets"

for module in marble-btpower ecc ecdh_generic bluetooth rfcomm bnep hci_vhci; do
    path=$modules/$module.ko
    grep -Eq "^[a-f0-9]{64} [ *]$module[.]ko$" "$modules/SHA256SUMS"
    vermagic=$(modinfo -F vermagic "$path")
    [[ $vermagic == '7.2.8 '* && $vermagic == *' aarch64' && $(modinfo -F name "$path") == "${module//-/_}" ]]
    install -m 0644 "$path" "$assets/"
done
grep -Eq '^[a-f0-9]{64} [ *]kernel-symbols$' "$modules/SHA256SUMS"
install -m 0644 "$modules/kernel-symbols" "$assets/"
if [[ -s $modules/SOURCE ]]; then install -m 0644 "$modules/SOURCE" "$assets/"; fi
(cd "$assets"; sha256sum ./*.ko kernel-symbols > SHA256SUMS
    if [[ -f SOURCE ]]; then sha256sum SOURCE >> SHA256SUMS; fi)
install -m 0755 "$bluebinder" "$contents/bluebinder"
cp -p -- "$source"/{prepare-sidecar-bluetooth.sh,marble-halium-bluetooth-device.service,marble-halium-bluebinder.service,96-marble-halium-bluebinder.conf} "$contents/"
tar --exclude='._*' --exclude='.DS_Store' -C "$work" -czf "$work/rpmbuild/SOURCES/$name-$version.tar.gz" "$name-$version"
rpmbuild --define "_topdir $work/rpmbuild" --define '_unitdir /usr/lib/systemd/system' --target aarch64 -bb "$spec"
install -m 0644 "$work/rpmbuild/RPMS/aarch64/$name"-*.aarch64.rpm "$work/out/"
(cd "$work/out"; sha256sum ./*.rpm > SHA256SUMS)
mv -T "$work/out" "$output"
