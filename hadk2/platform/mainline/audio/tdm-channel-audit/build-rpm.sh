#!/bin/bash
export COPYFILE_DISABLE=1
# SPDX-License-Identifier: GPL-2.0-only
# Only runs on the build VM. No RPM installation or module loading.
set -euo pipefail
export LC_ALL=C
here=$(cd "$(dirname "$0")" && pwd)
prev=$here/../v9-shmem
old=$(realpath -e "$1")
build=$(realpath -e "$2")
order=$(realpath -e "$3")
map=$(realpath -e "$4")
out=$(realpath -m "$5")
[ ! -e "$out" ]
printf '%s  %s\n' \
 dfbd20ed2ff3153daa078f963668e6930b1103cc06dfc42bed154d58da5f61f1 "$old" \
 c5e4f57b0f2dd0312b950799f185dab615f847701b057c30f004644970e5e389 "$order" \
 87a14192d1b945c3acc354523702baf74ba038a41e1bfad653e0c5adedd050bf "$prev/test-loader.py" |sha256sum -c -
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
payload=$tmp/payload
native=$payload/usr/share/marble-native-aw88263s
loader=$payload/usr/libexec/marble-native-aw88263s/prepare-audio.sh
mkdir "$payload"
(cd "$payload" && rpm2cpio "$old" | cpio -idm --quiet --no-absolute-filenames)
(cd "$native"; sha256sum -c --strict SHA256SUMS)
printf '%s  %s\n' fac350e10e22a2c8eec36f6cf3932999ac04b9e75888bfa0f99dba0573eea239 "$loader" | sha256sum -c -
for section in .text .rodata .init.text .exit.text .data; do
    llvm-objcopy-19 --dump-section "$section=$tmp/old$section" "$native/snd-q6apm.ko" /dev/null
    llvm-objcopy-19 --dump-section "$section=$tmp/ref$section" "$build/candidate/snd-q6apm.ko" /dev/null
    cmp "$tmp/old$section" "$tmp/ref$section"
done
core=$build/endpoint/snd-q6apm.ko
[ "$(modinfo -F name "$core")" = snd_q6apm ]
[ "$(modinfo -F version "$core")" = r56.tdm-line1 ]
[ "$(modinfo -F vermagic "$core" | xargs)" = '7.2.8 SMP preempt mod_unload aarch64' ]
[ "$(modinfo -F depends "$core")" = apr,snd-soc-core ]
modinfo -F parm "$core" | grep -q '^marble_tdm_endpoint:'
[ ! -s "$build/endpoint/unresolved" ]
[ "$(grep -oF 'r56.pcm-size1' "$loader" | wc -l)" = 2 ]
sed -i 's/r56\.pcm-size1/r56.tdm-line1/g' "$loader"
sh -n "$loader"
install -m644 "$core" "$native/"
(cd "$native"; sha256sum *.ko > SHA256SUMS; chmod 0664 SHA256SUMS)
CC=gcc python3 "$prev/verify-encoder.py" "$build" > "$tmp/encoder.json"
CC=gcc python3 "$here/verify-endpoint.py" "$build" "$map" > "$tmp/endpoint.json"
sed 's/r56\.pcm-size1/r56.tdm-line1/g' "$prev/test-loader.py" > "$tmp/test-loader.py"
python3 "$tmp/test-loader.py" "$loader" "$order"
rpmbuild -bb --target aarch64 --define "_topdir $tmp/rpmbuild" --define "_sourcedir $tmp" "$here/audio.spec"
pkg=$tmp/rpmbuild/RPMS/aarch64/adaptation-marble-native-aw88263s-0.1-10.aarch64.rpm
rpm -K --nosignature "$pkg"
python3 "$here/review-rpm.py" "$old" "$pkg" "$payload" > "$tmp/review.json"
mkdir "$out"
install -m644 "$pkg" "$tmp/encoder.json" "$tmp/endpoint.json" "$tmp/review.json" "$loader" "$native/SHA256SUMS" "$out/"
sha256sum "$pkg" "$native/snd-q6apm.ko"
