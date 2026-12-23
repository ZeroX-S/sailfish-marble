#!/bin/bash
export COPYFILE_DISABLE=1
# Package the checked Android dual-interface supplicant and native controller.
set -euo pipefail
export LC_ALL=C
if [[ $# != 2 || $(uname -s) != Linux ]]; then
    printf 'Usage (Linux): %s VERIFIED_WIFI_CONTROL_PAYLOAD NEW_OUTPUT_DIRECTORY\n' "$0" >&2
    exit 2
fi
fixture=$(realpath -- "$1")
parent=$(realpath -- "$(dirname -- "$2")")
output=$parent/$(basename -- "$2")
[[ ! -e $output && ! -L $output ]]
here=$(cd -- "$(dirname -- "$0")" && pwd -P)
source=$(cd -- "$here/../../mainline/wifi-control" && pwd -P)
spec=$here/../rpm/adaptation-marble-halium-wlan-station.spec
(cd "$fixture"; sha256sum -c --quiet --strict SHA256SUMS)
for binary in wpa_supplicant run-android-wifi wifi-connman-controller v9-wifi-profile; do
    [[ -f $fixture/$binary && ! -L $fixture/$binary ]]
    file "$fixture/$binary" | grep -Fq 'ARM aarch64'
done
readelf -l "$fixture/wpa_supplicant" | grep -Fq '/system/bin/linker64'
readelf -d "$fixture/wpa_supplicant" | grep -Fq 'android.hardware.wifi.supplicant@1.4.so'
strings "$fixture/wpa_supplicant" | grep -Fx 'fi.w1.wpa_supplicant1' >/dev/null
[[ $(modinfo -F vermagic "$fixture/marble_wlan_state.ko") == '7.2.8 '* ]]
[[ -s $fixture/BUILD-INPUTS.sha256 && -s $fixture/COPYING.wpa && -s $fixture/COPYING.dbus ]]

work=$(mktemp -d -- "$parent/.marble-wifi-control.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
name=$(rpmspec -q --srpm --qf '%{name}' "$spec")
version=$(rpmspec -q --srpm --qf '%{version}' "$spec")
package=$name-$version
payload=$work/$package
mkdir -p "$work"/{rpmbuild/{BUILD,BUILDROOT,RPMS,SOURCES,SPECS,SRPMS},bundle/source} "$payload/source"
cp -- "$fixture"/{wpa_supplicant,run-android-wifi,wifi-connman-controller,v9-wifi-profile,marble_wlan_state.ko,BUILD-INPUTS.sha256,COPYING.wpa,COPYING.dbus} "$payload/"
for script in start-wifi-control launch-android-wifi enter-android-wifi check-control-ready initialize-connman-storage; do
    cp -- "$source/$script.sh" "$payload/"
done
cp -- "$source"/*.conf "$payload/"
cp -- "$here/marble-halium-wlan-station.service" "$payload/"
cp -a -- "$source/." "$payload/source/"
cp -- "$spec" "$0" "$payload/source/"
if [[ -f $fixture/SOURCE.json ]]; then cp -- "$fixture/SOURCE.json" "$payload/source/"; fi
(cd "$payload"; sha256sum ./*.sh wpa_supplicant run-android-wifi wifi-connman-controller v9-wifi-profile marble_wlan_state.ko > SHA256SUMS)
tar --exclude='._*' --exclude='.DS_Store' -C "$work" -czf "$work/rpmbuild/SOURCES/$package.tar.gz" "$package"
rpmbuild --define "_topdir $work/rpmbuild" --target aarch64 -ba "$spec"
install -m 0644 "$work/rpmbuild/RPMS/aarch64/$package"-*.aarch64.rpm "$work/bundle/"
install -m 0644 "$work/rpmbuild/SRPMS/$package"-*.src.rpm "$work/bundle/source/"
(cd "$work/bundle"; sha256sum -- *.aarch64.rpm source/*.src.rpm > SHA256SUMS)
mv -T -- "$work/bundle" "$output"
