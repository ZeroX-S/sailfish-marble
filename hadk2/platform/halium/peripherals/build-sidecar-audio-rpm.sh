#!/bin/bash
export COPYFILE_DISABLE=1
set -euo pipefail
export LC_ALL=C

if [[ $# != 4 || $(uname -s):$(uname -m) != Linux:aarch64 ]]; then
    printf 'Usage (ARM64 Linux): %s VERIFIED_PULSE_BUNDLE AUDIO_HARDWARE PINCTRL_SHA256 NEW_OUTPUT_DIR\n' "$0" >&2
    exit 2
fi
source=$(cd -- "$(dirname -- "$0")" && pwd -P)
pulse=$(realpath -e -- "$1")
hardware=$(realpath -e -- "$2")
pinctrl_sha=$3
parent=$(cd -- "$(dirname -- "$4")" && pwd -P)
output=$parent/$(basename -- "$4")
[[ ! -e $output && ! -L $output && $pinctrl_sha =~ ^[a-f0-9]{64}$ ]]
(cd "$pulse"; sha256sum -c --strict SHA256SUMS)
(cd "$hardware"; sha256sum -c --strict SHA256SUMS)
(cd "$hardware/firmware"; sha256sum -c --strict SHA256SUMS)
printf '%s  %s\n' "$pinctrl_sha" "$hardware/pinctrl-sm8450-lpass-lpi.ko" | sha256sum -c -

work=$(mktemp -d -- "$parent/.marble-audio.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
spec=$source/../rpm/adaptation-marble-halium-audio.spec
name=$(rpmspec -q --srpm --qf '%{name}' "$spec")
version=$(rpmspec -q --srpm --qf '%{version}' "$spec")
package=$work/$name-$version
assets=$package/assets
mkdir -p "$assets/modules" "$package/firmware" "$package/pulse-modules" "$work"/{rpmbuild/SOURCES,out}

install -m 0644 "$source/marble-usb-audio-policy.xml" "$assets/audio-policy.xml"
install -m 0644 "$source/marble-usb-audio-mixer.conf" "$assets/mixer.conf"
cmp -s "$pulse/audio-policy.xml" "$assets/audio-policy.xml"
install -m 0755 "$pulse/modules/"{libdroid-util,libdroid-sink,libdroid-source,module-droid-card,module-droid-sink,module-droid-source}.so "$package/pulse-modules/"
awk '
    {print}
    $0 == "pinctrl-lpass-lpi.ko" {print "pinctrl-sm8450-lpass-lpi.ko"; seen++}
    END {exit !(seen == 1)}
' "$hardware/modules.load" > "$assets/modules.load"
while IFS= read -r file; do
    [[ $file =~ ^[a-zA-Z0-9._-]+\.ko$ ]]
    input=$hardware/modules/$file
    if [[ $file == pinctrl-sm8450-lpass-lpi.ko ]]; then input=$hardware/$file; fi
    install -m 0644 "$input" "$assets/modules/$file"
done < "$assets/modules.load"
while read -r _ path; do
    case "$path" in
        qcom/sm8450/SM8475-Xiaomi-Marble-tplg.bin|qcom/sm8475/xiaomi/marble/aw88261_acf.bin) ;;
        *) exit 2 ;;
    esac
    install -D -m 0644 "$hardware/firmware/$path" "$package/firmware/$path"
done < "$hardware/firmware/SHA256SUMS"
install -m 0644 "$hardware/firmware/SHA256SUMS" "$assets/firmware.sha256"
(cd "$assets"; sha256sum audio-policy.xml mixer.conf firmware.sha256 modules.load modules/*.ko > SHA256SUMS)
cp -- "$source"/{prepare-sidecar-audio.sh,activate-sidecar-audio.sh,98-marble-audio-prepare.conf,95-marble-audio-routing.conf,91-marble-halium-audio.rules} \
    "$source"/marble-halium-audio-{prepare,routing}.service "$package/"

tar --exclude='._*' --exclude='.DS_Store' -C "$work" -czf "$work/rpmbuild/SOURCES/$name-$version.tar.gz" "$name-$version"
rpmbuild --define "_topdir $work/rpmbuild" --target aarch64 -bb "$spec"
install -m 0644 "$work/rpmbuild/RPMS/aarch64/$name"-*.aarch64.rpm "$work/out/"
(cd "$work/out"; sha256sum ./*.rpm > SHA256SUMS)
mv -T "$work/out" "$output"
