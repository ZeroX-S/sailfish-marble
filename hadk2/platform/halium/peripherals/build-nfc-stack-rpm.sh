#!/bin/bash
export COPYFILE_DISABLE=1
set -euo pipefail
export LC_ALL=C

if [[ $# != 7 || $(uname -s):$(uname -m) != Linux:aarch64 ]]; then
    printf 'Usage (ARM64 Linux): %s MODULE MODULE_SHA256 NFCD NFCD_SHA256 NCICORE NCICORE_SHA256 NEW_OUTPUT_DIR\n' "$0" >&2
    exit 2
fi
source=$(cd -- "$(dirname -- "$0")" && pwd -P)
module=$(realpath -e -- "$1")
module_sha=$2
nfcd=$(realpath -e -- "$3")
nfcd_sha=$4
ncicore=$(realpath -e -- "$5")
ncicore_sha=$6
parent=$(cd -- "$(dirname -- "$7")" && pwd -P)
output=$parent/$(basename -- "$7")
[[ ! -e $output && ! -L $output && $module_sha =~ ^[a-f0-9]{64}$ &&
   $nfcd_sha =~ ^[a-f0-9]{64}$ && $ncicore_sha =~ ^[a-f0-9]{64}$ ]]
printf '%s  %s\n' "$module_sha" "$module" "$nfcd_sha" "$nfcd" "$ncicore_sha" "$ncicore" | sha256sum -c -
vermagic=$(modinfo -F vermagic "$module")
[[ $vermagic == '7.2.8 '* && $vermagic == *' aarch64' && $(modinfo -F name "$module") == marble_nci ]]

work=$(mktemp -d -- "$parent/.marble-nfc.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
spec=$source/../rpm/adaptation-marble-halium-nfc.spec
name=$(rpmspec -q --srpm --qf '%{name}' "$spec")
version=$(rpmspec -q --srpm --qf '%{version}' "$spec")
contents=$work/$name-$version
mkdir -p "$work"/{rpmbuild/{BUILD,BUILDROOT,RPMS,SOURCES,SPECS,SRPMS},out} "$contents"
install -m 0644 "$module" "$contents/marble-nci.ko"
install -m 0755 "$nfcd" "$contents/nfcd"
install -m 0644 "$ncicore" "$contents/libncicore.so.1"
install -m 0644 "$source/../../marble-libncicore.conf" "$contents/marble-libncicore.conf"
cp -p -- "$source"/{prepare-sidecar-nfc.sh,marble-halium-nfc-device.service,90-marble-nfc-device.conf} "$contents/"
nm -u "$module" | awk '$1 == "U" { print $2 }' | sort -u > "$contents/imports"
[[ -s $contents/imports ]]
(cd "$contents"; sha256sum marble-nci.ko imports > SHA256SUMS)
tar --exclude='._*' --exclude='.DS_Store' -C "$work" -czf "$work/rpmbuild/SOURCES/$name-$version.tar.gz" "$name-$version"
rpmbuild --define "_topdir $work/rpmbuild" --define '_unitdir /usr/lib/systemd/system' \
    --target aarch64 -bb "$spec"
install -m 0644 "$work/rpmbuild/RPMS/aarch64/$name"-*.aarch64.rpm "$work/out/"
(cd "$work/out"; sha256sum ./*.rpm > SHA256SUMS)
mv -T "$work/out" "$output"
