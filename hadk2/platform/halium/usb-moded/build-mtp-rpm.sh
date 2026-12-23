#!/bin/bash
export COPYFILE_DISABLE=1
set -euo pipefail
export LC_ALL=C

if [[ $# != 1 || $(uname -s) != Linux ]]; then
    printf 'Usage (Linux): %s NEW_OUTPUT_DIRECTORY\n' "$0" >&2
    exit 2
fi
source=$(cd -- "$(dirname -- "$0")" && pwd -P)
spec=$source/../rpm/adaptation-marble-halium-mtp.spec
parent=$(cd -- "$(dirname -- "$1")" && pwd -P)
output=$parent/$(basename -- "$1")
[[ ! -e $output && ! -L $output ]]

work=$(mktemp -d -- "$parent/.marble-mtp-rpm.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
name=$(rpmspec -q --srpm --qf '%{name}' "$spec")
version=$(rpmspec -q --srpm --qf '%{version}' "$spec")
package=$name-$version
mkdir -p "$work"/{rpmbuild/{BUILD,BUILDROOT,RPMS,SOURCES,SPECS,SRPMS},bundle} "$work/$package"
cp -- "$source"/{20-marble-configfs.ini,mtp_mode.ini,prepare-configfs.sh,20-marble-configfs.conf,mtp-window.sh,marble-usb-mtp-window.service} "$work/$package/"
cp -- "$source"/{check-ucsi-data-host.sh,90-marble-ucsi-data.rules} "$work/$package/"
tar --exclude='._*' --exclude='.DS_Store' -C "$work" -czf "$work/rpmbuild/SOURCES/$package.tar.gz" "$package"
rpmbuild --define "_topdir $work/rpmbuild" --target noarch -bb "$spec"
install -m 0644 "$work/rpmbuild/RPMS/noarch/$package"-*.noarch.rpm "$work/bundle/"
(cd "$work/bundle" && sha256sum -- *.noarch.rpm > SHA256SUMS)
mv -T -- "$work/bundle" "$output"
