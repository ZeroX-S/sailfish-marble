#!/bin/bash
export COPYFILE_DISABLE=1
set -euo pipefail
export LC_ALL=C

if [[ $# != 2 || $(uname -s):$(uname -m) != Linux:aarch64 ]]; then
    printf 'Usage (ARM64 Linux): %s VERIFIED_PAYLOAD NEW_OUTPUT_DIR\n' "$0" >&2
    exit 2
fi
source=$(cd -- "$(dirname -- "$0")" && pwd -P)
payload=$(realpath -e -- "$1")
parent=$(cd -- "$(dirname -- "$2")" && pwd -P)
output=$parent/$(basename -- "$2")
[[ ! -e $output && ! -L $output ]]
(cd "$payload"; sha256sum -c SHA256SUMS)

work=$(mktemp -d -- "$parent/.marble-vibrator.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
spec=$source/../rpm/adaptation-marble-halium-vibrator.spec
name=$(rpmspec -q --srpm --qf '%{name}' "$spec")
version=$(rpmspec -q --srpm --qf '%{version}' "$spec")
contents=$work/$name-$version
mkdir -p "$work"/{rpmbuild/{BUILD,BUILDROOT,RPMS,SOURCES,SPECS,SRPMS},out} "$contents/vibrator"
cp -p -- "$source"/{start-sidecar-vibrator.sh,marble-halium-vibrator.service,marble-halium-vibrator-ngfd.conf} "$contents/"
cp -p -- "$source"/phone-vibrator-probe.sh "$contents/vibrator/"
cp -p -- "$payload"/COPYING.ngfd-vibrator "$contents/"
cp -p -- "$payload"/{marble-android-vibrator,qcom-spmi-haptics.ko,kernel-symbols,libc++_shared.so,libngfd_droid-vibrator.so,50-droid-vibrator.ini} "$contents/vibrator/"
(
    cd "$contents/vibrator"
    find . -type f ! -name SHA256SUMS -print0 | sort -z | xargs -0 sha256sum > SHA256SUMS
)
tar --exclude='._*' --exclude='.DS_Store' -C "$work" -czf "$work/rpmbuild/SOURCES/$name-$version.tar.gz" "$name-$version"
rpmbuild --define "_topdir $work/rpmbuild" --define '_unitdir /usr/lib/systemd/system' \
    --target aarch64 -bb "$spec"
install -m 0644 "$work/rpmbuild/RPMS/aarch64/$name"-*.aarch64.rpm "$work/out/"
(cd "$work/out"; sha256sum ./*.rpm > SHA256SUMS)
mv -T "$work/out" "$output"
