#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail
here=$(cd -- "$(dirname -- "$0")" && pwd)
kernel=$(realpath -e -- "${1:?prepared 7.2.8 kernel with accepted config and Module.symvers}")
inputs=$(realpath -e -- "${2:?verified lifecycle build input directory}")
out=$(realpath -m -- "${3:?output directory}")
[ "$(make -s -C "$kernel" LLVM=-19 kernelrelease)" = 7.2.8 ]
printf '%s  %s\n' \
 05f14324f57803f9a8151fc863eda63928d7ca486e0896e7e1a838541e9fb2de "$inputs/SHA256SUMS" \
 974636622debee1d29d8aa1b7d5527ac6fb42383d941e1058d66e6a5c530f064 "$kernel/Module.symvers" \
 6d83f96041c034a674397aea9ebfe39a74cc283b64a1ae7a8578a6cc3aced3f2 "$kernel/.config" | sha256sum -c --strict
(cd "$inputs"; sha256sum -c --strict SHA256SUMS)
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
cp "$inputs/r56/aw88261.c" "$inputs/r56/aw88261.h" "$work/"
mkdir "$work/aw88395" "$work/qdsp6"
cp "$kernel"/sound/soc/codecs/aw88395/*.h "$work/aw88395/"
cp "$inputs/native/q6apm-dai.c" "$work/qdsp6/"
cp -a "$inputs/native/qcom-headers/." "$work/"
patch --batch --forward --fuzz=0 -p4 -d "$work" < "$here/../aw88263s/aw88263s-register-map.patch"
patch --batch --forward --fuzz=0 -p4 -d "$work" < "$here/aw88263s-lifecycle.patch"
cp "$here/aw88263s-lifecycle.h" "$work/"
patch --batch --forward --fuzz=0 -p5 -d "$work/qdsp6" < "$here/q6apm-pcm-lifecycle.patch"
cp "$work/qdsp6/q6apm-dai.c" "$work/q6apm-release2.c"
patch --batch --forward --fuzz=0 -p5 -d "$work/qdsp6" < "$here/q6apm-pcm-position.patch"
python3 "$here/../aw88263s/validate-registers.py" "$work/aw88261.c" "$work/aw88261.h" --cc "${CC_TESTS:-cc}"
python3 "$here/validate-amplifier-lifecycle.py" "$work/aw88261.c" "$work/aw88261.h" "$work/aw88263s-lifecycle.h" --cc "${CC_TESTS:-cc}"
python3 "$here/validate-pcm-lifecycle.py" "$work/qdsp6/q6apm-dai.c" "$inputs/native/q6apm-dai.c" --previous "$work/q6apm-release2.c" --cc "${CC_TESTS:-cc}"
printf 'obj-m += snd-soc-aw88261.o q6apm-dai.o\nsnd-soc-aw88261-y := aw88261.o\nq6apm-dai-y := qdsp6/q6apm-dai.o\n' > "$work/Makefile"
make -C "$kernel" M="$work" LLVM=-19 W=1 \
 "KCFLAGS=-ffile-prefix-map=$work=/usr/src/marble-native-audio-lifecycle" modules
[ "$(modinfo -F version "$work/snd-soc-aw88261.ko")" = r56.aw88263s2 ]
[ "$(modinfo -F version "$work/q6apm-dai.ko")" = r56.7.lifecycle2 ]
mkdir -p -- "$out"
for name in snd-soc-aw88261 q6apm-dai; do
 [ "$(modinfo -F vermagic "$work/$name.ko")" = '7.2.8 SMP preempt mod_unload aarch64' ]
 install -m644 "$work/$name.ko" "$out/$name.ko"
 llvm-nm-19 --undefined-only "$work/$name.ko" > "$out/$name-imports.txt"
done
(cd "$out"; sha256sum snd-soc-aw88261.ko q6apm-dai.ko > SHA256SUMS)
printf 'audio_lifecycle_build=ready|kernel=7.2.8|aw=r56.aw88263s2|pcm=r56.7.lifecycle2|hardware_tests=not-run\n'
