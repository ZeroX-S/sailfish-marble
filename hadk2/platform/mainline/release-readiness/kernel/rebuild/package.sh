#!/bin/bash
export COPYFILE_DISABLE=1
# Create and test a side-by-side, scriptless kernel RPM in an empty RPM root.
# Never install this package in the host OS or the test device.
set -euo pipefail
export LC_ALL=C PATH=/usr/lib/llvm-19/bin:$PATH SOURCE_DATE_EPOCH=1796083200
v=7.2.8-marble-hadk1
name=kernel-adaptation-halium-marble-hadk1
ws=$PWD
[[ "$ws" = /var/tmp/marble-kabi.* ]]
[ ! -e packaging ]
[ -s release-tree/coverage.json ]
[ -s migration.json ]
grep -Fq 'loader_stage=verified' staging.log
[ ! -s depmod-crc.log ] && [ ! -s depmod-system.log ] || exit 3
(cd release-tree;sha256sum -c --quiet SHA256SUMS)
t=$(mktemp -d "$ws/rpm-verify.XXXXXXXX")
trap 'rm -rf -- "$t"' EXIT
dir=$t/payload
meta=$dir/usr/lib/marble-kernel/$v
mkdir -p "$dir/lib/modules" "$dir/usr/lib/modules" "$meta" "$t/result"
cp -a release-tree/lib/modules/"$v" "$dir/lib/modules/"
ln -s "../../../lib/modules/$v" "$dir/usr/lib/modules/$v"
[ -d "$dir/usr/lib/modules/$v" ]
cp release-tree/metadata/Image "$meta/"
cp release-tree/metadata/.config "$meta/config"
cp release-tree/metadata/System.map "$meta/"
cp release-tree/Module.symvers "$meta/"
cp release-tree/coverage.json "$meta/"
[ "$(find "$dir" -type l|wc -l)" = 1 ]
find "$dir" -type d -exec chmod 755 {} +
find "$dir" -type f -exec chmod 644 {} +
(cd "$dir";find . -type f -print0|LC_ALL=C sort -z|xargs -0 sha256sum > "$t/digests")
[ "$(wc -l < "$t/digests")" -gt 1300 ]
cp "$t/digests" "$meta/SHA256SUMS"
rpmbuild -bb --define "_topdir $t/build" --define "_sourcedir $t" --define "_buildhost marble-hadk" --define '_binary_payload w6.zstdio' --define 'clamp_mtime_to_source_date_epoch 1' --define 'use_source_date_epoch_as_buildtime 1' rebuild/candidate.spec
pkg=$t/build/RPMS/aarch64/$name-7.2.8-1.aarch64.rpm
rpm -K --nosignature "$pkg"
[ -z "$(rpm -qp --scripts "$pkg")" ]
[ -z "$(rpm -qp --triggers "$pkg")" ]
rpm -qpl "$pkg" > "$t/result/files.list"
if grep -vE '^(/(usr/)?lib/modules/7[.]2[.]8-marble-hadk1|/usr/lib/marble-kernel/7[.]2[.]8-marble-hadk1)(/|$)' "$t/result/files.list";then exit 4;fi
# Hard reject bootloader, Android, service and unrelated filesystem payloads.
if grep -Eq '(^/boot|^/etc|^/dev|[.]dtb$|[.]itb$|[.]img$|[.]service$|/firmware/.*[.]mbn$)' "$t/result/files.list";then exit 5;fi
mkdir "$t/trial"
db(){ rpm --root "$t/trial" "$@"; }
db --initdb
db -i --test "$pkg"
db -i "$pkg"
db -V --noscripts "$name"
(cd "$t/trial";sha256sum -c --quiet "usr/lib/marble-kernel/$v/SHA256SUMS")
cmp "$dir/usr/lib/marble-kernel/$v/Image" "$t/trial/usr/lib/marble-kernel/$v/Image"
[ -d "$t/trial/usr/lib/modules/$v" ]
modinfo -b "$t/trial" -k "$v" -F vermagic qcom_iris|grep -F "$v "
db -e --test "$name"
db -e "$name"
[ ! -e "$t/trial/lib/modules/$v" ] && [ ! -L "$t/trial/usr/lib/modules/$v" ] && [ ! -e "$t/trial/usr/lib/marble-kernel/$v" ] ||exit 6
install -m644 "$pkg" "$t/result/"
(cd "$t/result";sha256sum *.rpm files.list >SHA256SUMS;cat SHA256SUMS)
mv "$t/result" packaging
echo "offline_rpm=pass|paths=$(wc -l < packaging/files.list)|install_verify_erase=pass|phone_changed=0|boot_image=0"
