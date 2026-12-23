#!/bin/bash
export COPYFILE_DISABLE=1
set -euo pipefail
export LC_ALL=C

[[ $# = 2 && $(uname -s) = Linux ]] || {
    printf 'Usage (Linux): %s CHECKED_MODULE_DIRECTORY NEW_OUTPUT_DIRECTORY\n' "$0" >&2
    exit 2
}
source=$(cd -- "$(dirname -- "$0")" && pwd -P)
input=$(cd -- "$1" && pwd -P)
parent=$(cd -- "$(dirname -- "$2")" && pwd -P)
output=$parent/$(basename -- "$2")
[[ ! -e $output && ! -L $output ]]
module=qcom_battmgr.ko.zst
expected=$(awk -v name="$module" '$2 == name { print $1 }' "$input/compressed.sha256")
[[ $expected =~ ^[a-f0-9]{64}$ ]]
printf '%s  %s\n' "$expected" "$input/$module" | sha256sum -c -

work=$(mktemp -d "$parent/.marble-battery-rpm.XXXXXXXX")
trap 'rm -r -- "$work"' EXIT
name=adaptation-marble-halium-battery-0.1
stage=$work/$name
mkdir -p "$stage" "$work"/rpmbuild/{BUILD,BUILDROOT,RPMS,SOURCES,SPECS,SRPMS} "$work/output"
zstd -qdc "$input/$module" > "$stage/qcom_battmgr.ko"
strings "$stage/qcom_battmgr.ko" | grep -E '^vermagic=7\.2\.8 .+aarch64$'
printf '%s  /usr/lib/modules/7.2.8/kernel/drivers/power/supply/%s\n' "$expected" "$module" > "$stage/kernel-module.sha256"
cp "$source/prepare-sidecar-battery.sh" "$stage/prepare.sh"
cp "$source/marble-halium-battery.service" "$stage/"
(cd "$stage"; sha256sum qcom_battmgr.ko kernel-module.sha256 > SHA256SUMS)
tar --exclude='._*' --exclude='.DS_Store' -czf "$work/rpmbuild/SOURCES/$name.tar.gz" -C "$work" "$name"
rpmbuild --define "_topdir $work/rpmbuild" --target aarch64 -bb "$source/../rpm/adaptation-marble-halium-battery.spec"
install -m 0644 "$work/rpmbuild/RPMS/aarch64/$name"-*.aarch64.rpm "$work/output/"
mkdir "$work/verify"
rpm2cpio "$work"/output/*.rpm | (cd "$work/verify"; cpio -id --quiet --no-absolute-filenames)
cmp "$stage/qcom_battmgr.ko" "$work/verify/usr/share/marble-halium/battery/qcom_battmgr.ko"
(cd "$work/output"; sha256sum -- *.rpm > SHA256SUMS)
mv -T -- "$work/output" "$output"
