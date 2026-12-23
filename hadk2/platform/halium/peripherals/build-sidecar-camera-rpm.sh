#!/bin/bash
export COPYFILE_DISABLE=1
set -euo pipefail
export LC_ALL=C

if [[ ( $# != 3 && $# != 4 ) || $(uname -s):$(uname -m) != Linux:aarch64 ]]; then
    printf 'Usage (ARM64 Linux): %s CAMERA_PAYLOAD GSTREAMER_DROID_RPM [AVC_PLUGIN_BUNDLE] NEW_OUTPUT_DIR\n' "$0" >&2
    exit 2
fi
source=$(cd -- "$(dirname -- "$0")" && pwd -P)
payload=$(realpath -e -- "$1")
gst=$(realpath -e -- "$2")
destination=${!#}
parent=$(cd -- "$(dirname -- "$destination")" && pwd -P)
output=$parent/$(basename -- "$destination")
[[ ! -e $output && ! -L $output ]]
printf '%s  %s\n' c0b32f617c4e74fe19e41ac869b40428f3ce45eb4f0dbbc83097ca54e7abd5fa "$gst" |
    sha256sum -c -
(cd "$payload"; sha256sum -c SHA256SUMS)
avc=
rpm_release=2
if [[ $# = 4 ]]; then
    avc=$(realpath -e -- "$3")
    (cd "$avc"; sha256sum -c SHA256SUMS)
    patch=$source/../../mainline/camera-libcamera/gst-droid-20261102-preview-avc.patch
    grep -Fxq 'gst_droid_commit=7335ebcaff1f7a0207f30c3057b3ef8afad675a8' "$avc/SOURCE"
    grep -Fxq "gst_droid_patch_sha256=$(sha256sum "$patch" | awk '{print $1}')" "$avc/SOURCE"
    helper=$source/set-swcodec-mount-readonly.c
    grep -Fxq "avc_mount_helper_source_sha256=$(sha256sum "$helper" | awk '{print $1}')" "$avc/SOURCE"
    for file in libgstdroid.so set-codec-mount-readonly; do
        readelf -h "$avc/$file" | grep -Eq 'Machine:[[:space:]]+AArch64'
    done
    rpm_release=3
fi

work=$(mktemp -d -- "$parent/.marble-camera.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
spec=$source/../rpm/adaptation-marble-halium-camera.spec
name=$(rpmspec -q --srpm --qf '%{name}' "$spec")
version=$(rpmspec -q --srpm --qf '%{version}' "$spec")
contents=$work/$name-$version
mkdir -p "$work"/{rpmbuild/{BUILD,BUILDROOT,RPMS,SOURCES,SPECS,SRPMS},out} "$contents"/{camera,gst}
cp -p -- "$source"/{start-sidecar-camera.sh,marble-halium-camera.service,marble-halium-camera-environment.sh,marble-camera-resource.conf} "$contents/"
cp -p -- "$source"/phone-android-camera3.sh "$contents/camera/"
cp -p -- "$payload"/{load.order,media-ctl} "$contents/camera/"
cp -rp -- "$payload"/{modules,android-camera3} "$contents/camera/"
(
    cd "$contents/gst"
    rpm2cpio "$gst" | cpio --extract --make-directories --preserve-modification-time --quiet \
        ./usr/lib64/gstreamer-1.0/libgstdroid.so ./usr/lib64/libgstdroid-1.0.so.1.0.0 \
        './usr/share/licenses/*/COPYING'
    cmp ./usr/lib64/gstreamer-1.0/libgstdroid.so "$payload/sailfish-gst/plugins/libgstdroid.so"
    cmp ./usr/lib64/libgstdroid-1.0.so.1.0.0 "$payload/sailfish-gst/lib/libgstdroid-1.0.so.0"
    cp -p ./usr/share/licenses/*/COPYING "$contents/COPYING.gstreamer-droid"
)
if [[ -n $avc ]]; then
    install -m 0755 "$avc/libgstdroid.so" "$contents/gst/usr/lib64/gstreamer-1.0/libgstdroid.so"
    install -D -m 0755 "$avc/set-codec-mount-readonly" "$contents/camera/software-avc/set-codec-mount-readonly"
    install -m 0644 "$avc/SOURCE" "$contents/camera/software-avc/SOURCE"
fi
(
    cd "$contents/camera"
    find . -type f ! -name SHA256SUMS -print0 | sort -z | xargs -0 sha256sum > SHA256SUMS
)
tar --exclude='._*' --exclude='.DS_Store' -C "$work" -czf "$work/rpmbuild/SOURCES/$name-$version.tar.gz" "$name-$version"
rpmbuild --define "_topdir $work/rpmbuild" --define '_unitdir /usr/lib/systemd/system' \
    --define "marble_camera_release $rpm_release" \
    --target aarch64 -bb "$spec"
install -m 0644 "$work/rpmbuild/RPMS/aarch64/$name"-*.aarch64.rpm "$work/out/"
(cd "$work/out"; sha256sum ./*.rpm > SHA256SUMS)
mv -T "$work/out" "$output"
