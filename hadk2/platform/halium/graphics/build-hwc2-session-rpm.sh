#!/bin/bash
export COPYFILE_DISABLE=1
set -euo pipefail
export LC_ALL=C

if [[ $# -lt 3 || $# -gt 4 || $(uname -s):$(uname -m) != Linux:aarch64 ]]; then
    printf 'Usage (ARM64 Linux): %s VERIFIED_PROBE_DIRECTORY {QT_INPUT_RPM_DIRECTORY|--rpm-only} NEW_OUTPUT_DIRECTORY [HARDWARE_MANIFEST]\n' "$0" >&2
    exit 2
fi
source=$(cd -- "$(dirname -- "$0")" && pwd -P)
probes=$(realpath -e -- "$1")
rpms=
if [[ $2 != --rpm-only ]]; then
    rpms=$(realpath -e -- "$2")
fi
spec=$source/../rpm/adaptation-marble-halium-hwc2-session.spec
parent=$(cd -- "$(dirname -- "$3")" && pwd -P)
output=$parent/$(basename -- "$3")
[[ ! -e $output && ! -L $output ]]
manifest=$(realpath -e -- "${4:-$source/hwc2-hardware.sha256}")

work=$(mktemp -d -- "$parent/.marble-hwc2-session.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
name=$(rpmspec -q --srpm --qf '%{name}' "$spec")
version=$(rpmspec -q --srpm --qf '%{version}' "$spec")
package=$name-$version
mkdir -p "$work"/{rpmbuild/{BUILD,BUILDROOT,RPMS,SOURCES,SPECS,SRPMS},bundle} "$work/$package"
(
    cd "$probes"
    sha256sum -c --strict "$source/hwc2-probes.sha256"
)
if [[ -n $rpms ]]; then
    (cd "$rpms" && sha256sum -c --strict "$source/qt-input-rpms.sha256")
fi
cp -- "$source"/{start-sidecar-hwc2-session.sh,start-sailfish-ui.sh,prepare-sidecar-hwc2-lxc.sh,prepare-marble-sde-atomic-sync.sh,lipstick-hwc2.conf,marble-halium-hwc2-prepare.service,marble-halium-hwc2-session.service,96-marble-hwc2-prepare.conf} \
    "$work/$package/"
cp -- "$manifest" "$work/$package/hwc2-hardware.sha256"
cp -- "$source/../../mainline/kgsl-7.2.8/probe-phone-kgsl.sh" "$work/$package/"
cp -- "$source/../../mainline/phone-graphics-touch.sh" "$work/$package/"
cp -- "$probes"/{egl-probe,hwc2-probe} "$work/$package/"
mkdir "$work/include"
ln -s /usr/include/libdrm "$work/include/drm"
cc -std=gnu11 -Os -static -s -Wall -Wextra -Werror -I "$work/include" \
    "$source/../../probe-native-drm.c" -o "$work/$package/probe-native-drm"
if [[ -n $rpms ]]; then
    while read -r _ file; do install -m 0644 "$rpms/$file" "$work/bundle/"; done < "$source/qt-input-rpms.sha256"
fi
tar --exclude='._*' --exclude='.DS_Store' -C "$work" -czf "$work/rpmbuild/SOURCES/$package.tar.gz" "$package"
rpmbuild --define "_topdir $work/rpmbuild" --target aarch64 -bb "$spec"
install -m 0644 "$work/rpmbuild/RPMS/aarch64/$package"-*.aarch64.rpm "$work/bundle/"
(cd "$work/bundle" && sha256sum -- *.rpm > SHA256SUMS)
mv -T -- "$work/bundle" "$output"
