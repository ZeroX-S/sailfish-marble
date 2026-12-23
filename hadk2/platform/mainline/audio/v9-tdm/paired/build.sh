#!/bin/bash
export COPYFILE_DISABLE=1
# SPDX-License-Identifier: GPL-2.0-only
# Build the matching PRM provider and TDM sink. Reuse the exact native6 payload.
set -euo pipefail
export LC_ALL=C
here=$(cd -- "$(dirname -- "$0")" && pwd)
kernel=$(realpath -e "$1")
previous=$(realpath -e "$2")
out=$(realpath -m "$3")
reference=$(realpath -e "$4")
[ ! -e "$out" ] && [ "$(uname -m)" = aarch64 ] || exit 1
dsp=$kernel/sound/soc/qcom/qdsp6
printf '%s  %s\n' \
 086537cbf6d519781be039eb78e376f20c1cc4997739f43c63ea51d079ba8c5a "$reference" \
 bdf0f1291ba9ca5638cdbce24ce6b1337d85e560ad8b15eff549778de112f71e "$dsp/q6apm-lpass-dais.c" \
 28185888ceba34671c5c12283efabfdd87b86a8f5148d70ce1e1a5214ddadde6 "$dsp/q6apm.h" \
 b8f05122ceb6d4da3c9f1e906beb522e4d773fd7561f924260d6bf87e6249743 "$dsp/audioreach.h" \
 36c8044cb2633a0b73fa14ae8bb14f973431cadb1e5fade8be307033cba30d7b "$dsp/marble-voice-bridge.h" \
 511457a0e5f5e0e7ad6c3d8a779fc6e084a6bcc485e4562fd3b4be07709150a9 "$previous" \
 974636622debee1d29d8aa1b7d5527ac6fb42383d941e1058d66e6a5c530f064 "$kernel/Module.symvers" \
 6d83f96041c034a674397aea9ebfe39a74cc283b64a1ae7a8578a6cc3aced3f2 "$kernel/.config" \
 e4c879fe73d4898cde1c6fef93534297bcf9b503af7f7697c324c3f04ac24095 "$dsp/q6prm-clocks.c" \
 d18944ff33c97b4fd583915652191c94dfe0b065ecd0f09c452d8948e1fcc482 "$dsp/q6prm.h" \
 6336dffac3bd604ce03532e68fff4ca647470eb4ccf349e71f316a0c9f7dbb1b "$dsp/q6dsp-lpass-clocks.h" \
 3916d784ef3ec0fcd26d4d661debf104cd2f7976f2c0f08d519bab1731f58c35 "$kernel/include/dt-bindings/sound/qcom,q6dsp-lpass-ports.h" | sha256sum -c --strict
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
src=$work/src
payload=$work/payload
native=$payload/usr/share/marble-native-aw88263s
loader=$payload/usr/libexec/marble-native-aw88263s
mkdir "$payload" "$src"
(cd "$payload" && rpm2cpio "$previous" | cpio -idm --quiet --no-absolute-filenames)
(cd "$native"; sha256sum -c --strict SHA256SUMS)
printf '%s  %s\n' f151882b6534246f46e46b9c22994051a18730b827ee3767141d26ae51fdd80f "$loader/prepare-audio.sh" | sha256sum -c --strict
cp "$dsp"/{q6prm-clocks.c,q6prm.h,q6dsp-lpass-clocks.h} "$src/"
patch --batch --fuzz=0 -d "$src" -p1 < "$here/../marble-v9-bclk.patch"
patch --batch --fuzz=0 -d "$loader" -p1 < "$here/../prepare-v9-bclk.patch"
cp "$dsp/q6apm-lpass-dais.c" "$src/"
cp "$here"/marble-tdm*.h "$src/"
patch --batch --fuzz=0 -d "$src" -p1 < "$here/dais.patch"
patch --batch --fuzz=0 -d "$src" -p1 < "$here/latch.patch"
patch --batch --fuzz=0 -d "$loader" -p1 < "$here/loader.patch"
sh -n "$loader/prepare-audio.sh"
printf 'obj-m := q6apm-lpass-dais.o q6prm-clocks.o\n' > "$src/Makefile"
make -C "$kernel" M="$src" LLVM=-19 W=1 \
 "KCFLAGS=-Werror -I$dsp -ffile-prefix-map=$src=/usr/src/marble-v9-tdm" modules
ko=$src/q6prm-clocks.ko
[ "$(modinfo -F version "$ko")" = r56.v9-bclk2 ]
[ "$(modinfo -F vermagic "$ko")" = '7.2.8 SMP preempt mod_unload aarch64' ]
[ "$(modinfo -F name "$ko")" = q6prm_clocks ]
dai=$src/q6apm-lpass-dais.ko
[ "$(modinfo -F version "$dai")" = r56.v9-tdm1 ]
[ "$(modinfo -F name "$dai")" = q6apm_lpass_dais ]
[ "$(modinfo -F vermagic "$dai")" = '7.2.8 SMP preempt mod_unload aarch64' ]
[ "$(modinfo -F alias "$dai")" = "$(modinfo -F alias "$reference")" ]
[ "$(modinfo -F depends "$dai" |tr , '\n' |sort)" = "$(modinfo -F depends "$reference" |tr , '\n' |sort)" ]
modinfo -F depends "$ko" |tr , '\n' |grep -Fxq q6apm-lpass-dais
grep -qw marble_ter_tdm_clock_applied "$src/Module.symvers"
modinfo "$ko" "$dai"
(llvm-nm-19 --undefined-only "$ko"; llvm-nm-19 --undefined-only "$dai") > "$work/imports"
cat "$kernel/Module.symvers" "$src/Module.symvers" > "$work/exports"
python3 - "$work/exports" "$work/imports" <<'PY'
import sys
exports={line.split()[1] for line in open(sys.argv[1]) if line.strip()}
imports={line.split()[-1] for line in open(sys.argv[2]) if line.strip()}
assert {'q6prm_set_lpass_clock','of_machine_compatible_match','q6dsp_clock_dev_probe','marble_ter_tdm_clock_applied','audioreach_send_cmd_sync','audioreach_alloc_apm_cmd_pkt'} <= imports
assert not imports-exports,sorted(imports-exports)
print('provider_imports=ready|count='+str(len(imports)))
PY
install -m644 "$ko" "$dai" "$native/"
(cd "$native"; sha256sum q6apm-dai.ko q6apm-lpass-dais.ko q6prm-clocks.ko snd-soc-aw88261.ko snd-soc-sc8280xp.ko > SHA256SUMS)
chmod 0664 "$native/SHA256SUMS"
rpmbuild -bb --target aarch64 --define "_topdir $work/rpmbuild" --define "_sourcedir $work" "$here/audio.spec"
pkg=$work/rpmbuild/RPMS/aarch64/adaptation-marble-native-aw88263s-0.1-8.aarch64.rpm
rpm -K --nosignature "$pkg"
python3 "$here/review-rpm.py" "$previous" "$pkg" "$payload" > "$work/review.json"
mkdir -p "$out"
install -m644 "$pkg" "$src/q6prm-clocks.c" "$src/q6apm-lpass-dais.c" "$src"/marble-tdm*.h "$ko" "$dai" "$native/SHA256SUMS" "$loader/prepare-audio.sh" "$work/imports" "$work/review.json" "$out/"
llvm-objdump-19 -dr "$ko" > "$out/provider.asm"
llvm-objdump-19 -dr "$dai" > "$out/dais.asm"
readelf -n "$ko" "$dai" > "$out/build-ids"
sha256sum "$out"/*.rpm "$out"/*.ko
