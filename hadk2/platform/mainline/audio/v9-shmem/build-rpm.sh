#!/bin/bash
export COPYFILE_DISABLE=1
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail
export LC_ALL=C
here=$(cd "$(dirname "$0")" && pwd)
previous=$(realpath -e "$1")
dsp=$(realpath -e "$2")
order=$(realpath -e "$3")
out=$(realpath -m "$4")
[ ! -e "$out" ]
printf '%s  %s\n' \
 c81852774bafba85f4bfa1c481d74851112f1ad56a6fd202ab7c0e6902d4a815 "$previous" \
 c5e4f57b0f2dd0312b950799f185dab615f847701b057c30f004644970e5e389 "$order" |sha256sum -c -
[ "$(modinfo -F version "$dsp/candidate/snd-q6apm.ko")" = r56.pcm-size1 ]
[ "$(modinfo -F name "$dsp/candidate/snd-q6apm.ko")" = snd_q6apm ]
[ "$(modinfo -F vermagic "$dsp/candidate/snd-q6apm.ko" | xargs)" = '7.2.8 SMP preempt mod_unload aarch64' ]
[ "$(modinfo -F depends "$dsp/candidate/snd-q6apm.ko")" = apr,snd-soc-core ]
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
payload=$tmp/payload
native=$payload/usr/share/marble-native-aw88263s
loader=$payload/usr/libexec/marble-native-aw88263s
mkdir "$payload"
(cd "$payload" && rpm2cpio "$previous" | cpio -idm --quiet --no-absolute-filenames)
(cd "$native";sha256sum -c --strict SHA256SUMS)
printf '%s  %s\n' 840b468a04677171cebba18ea59c8e97ceb848b43d67d11bb442d620dea71bb9 "$loader/prepare-audio.sh" |sha256sum -c -
patch -p1 --batch --fuzz=0 -d "$loader" < "$here/loader.patch"
sh -n "$loader/prepare-audio.sh"
install -m644 "$dsp/candidate/snd-q6apm.ko" "$native/"
(cd "$native";sha256sum *.ko > SHA256SUMS;chmod 0664 SHA256SUMS)
CC=gcc python3 "$here/verify-encoder.py" "$dsp" > "$tmp/encoder.json"
python3 "$here/test-loader.py" "$loader/prepare-audio.sh" "$order"
rpmbuild -bb --target aarch64 --define "_topdir $tmp/rpmbuild" --define "_sourcedir $tmp" "$here/audio.spec"
pkg=$tmp/rpmbuild/RPMS/aarch64/adaptation-marble-native-aw88263s-0.1-9.aarch64.rpm
rpm -K --nosignature "$pkg"
python3 "$here/review-rpm.py" "$previous" "$pkg" "$payload" > "$tmp/review.json"
mkdir -p "$out"
install -m644 "$pkg" "$tmp/encoder.json" "$tmp/review.json" "$loader/prepare-audio.sh" "$native/SHA256SUMS" "$out/"
sha256sum "$pkg" "$native/snd-q6apm.ko"
