#!/bin/sh
set -eu
test "$(pwd -P)" = /var/lib/marble-hadk/build-fingerprint-v2
pack=$PWD/release
previous=../build-fingerprint/release
module=lib/modules/5.10.245-gki-g992742f9cdcc/extra/marble/goodix_tee.ko
mkdir -p "$pack/payload/${module%/*}"
cp "$previous/payload/$module" "$pack/payload/$module"
for part in etc/udev/rules.d usr/share/licenses/marble-fingerprint; do
    mkdir -p "$pack/payload/$part"
    cp -a "$previous/payload/$part/." "$pack/payload/$part/"
done
mkdir -p "$pack/rpms"
cp -a "$previous/rpms/." "$pack/rpms/"
p=$pack/payload/usr/libexec/marble-fingerprint
mkdir -p "$p" "$pack/evidence" "$pack/payload/usr/lib/systemd/system/sailfish-fpd.service.d"
for f in OTA-SHA256SUMS FW-SHA256SUMS hal.properties ld.config.txt fp-runtime gatekeeper \
    hwmanager property-service servicemanager startup-log probe-fp-aidl run-hal; do cp "bin/$f" "$p/"; done
for f in probe-private gbinder.conf ssd-view start-trial stop-trial; do cp "src/$f" "$p/"; done
cp src/install-fingerprint-v2.sh "$pack/"
cp src/units/marble-fp-hal.service "$pack/payload/usr/lib/systemd/system/"
cp src/units/sailfish-fpd.service.d/80-marble-fingerprint.conf "$pack/payload/usr/lib/systemd/system/sailfish-fpd.service.d/"
python3 src/verify-kernel.py >evidence/kernel.txt
cp evidence/build.txt evidence/kernel.txt evidence/calls.txt.gz "$pack/evidence/"
if [ "${1:-}" = verified ]; then
    for mode in fixture listeners no-uinput ota qti-protocol; do
        grep -q '^FP_QEMU_PASS' "evidence/qemu-$mode.txt"
        cp "evidence/qemu-$mode.txt" "$pack/evidence/"
    done
    grep -q '^QEMU_SYSTEMD_PASS' evidence/qemu-systemd.txt
    cp evidence/qemu-systemd.txt evidence/rpm-verified.txt evidence/installer-apply.txt \
        evidence/installer-dry.txt evidence/devicelock.txt evidence/paths-and-properties.txt \
        evidence/open-path.txt "$pack/evidence/"
fi
cd "$pack"
find . -type f ! -name SHA256SUMS -printf '%P\n' | LC_ALL=C sort >../tmp/manifest-paths
while IFS= read -r path; do sha256sum "$path" || exit 1; done <../tmp/manifest-paths >../tmp/manifest
mv ../tmp/manifest SHA256SUMS
sha256sum -c SHA256SUMS >/dev/null
