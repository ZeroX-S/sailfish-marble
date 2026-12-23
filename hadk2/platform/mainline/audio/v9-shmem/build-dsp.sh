#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Native arm64. Rebuild the exact r56.6 voice-enabled core first. Never edit
# either the reference tree or a running system's installed module directory.
set -euo pipefail
export LC_ALL=C PATH=/usr/lib/llvm-19/bin:$PATH
here=$(cd "$(dirname "$0")" && pwd)
release=$(realpath -e "$1")
out=$(realpath -m "$2")
kernel=$(realpath -e "$3")
voice=$release/r56.6-voicecall
[ "$(uname -m)" = aarch64 ]
[ ! -e "$out" ]
printf '%s  %s\n' \
 974636622debee1d29d8aa1b7d5527ac6fb42383d941e1058d66e6a5c530f064 "$release/Module.symvers" \
 441fda1b9d42630f7e5097bf7c4e53f86d7994ab36ce021829a2c36b2d0d5cf2 "$release/r56-linux.config" \
 e7dbb6f2ad1618cb444e1cb3175b80d351e7897dec12c7f1bd59063f8c7e03f3 "$voice/build/snd-q6apm.ko" \
 72541bcfd0ee85b76b05fe9ac8c6b95d7ef701262f0ee60217b7fe70d390127b "$voice/source/build-kernel-voice.sh" \
 6622efe84163d7531919754ff84315254e073dc673c36e9c0a73736c43069232 "$voice/source/marble_voice_gpr.c" \
 ea8a92f756c2312474782bc117cce8810b17aff3660d79ca81a6d1b30ccb9f2c "$voice/source/marble-voice-kernel.h" \
 f03055eff75afb5cd526ffcba5b964e53a38b43aa1e1201b72389be640748fff "$voice/source/marble-voice-uapi.h" \
 54f9793df2647af7ea954c3b3e530d2a1f2441a46950b286ad502047b57e6a7e "$kernel/sound/soc/qcom/qdsp6/audioreach.c" \
 b8f05122ceb6d4da3c9f1e906beb522e4d773fd7561f924260d6bf87e6249743 "$kernel/sound/soc/qcom/qdsp6/audioreach.h" \
 7b6f0efd136f19decb6e2a3075daf2487d895fd12e28460fe589a5606a79df4f "$kernel/sound/soc/qcom/qdsp6/q6apm.c" \
 e5495fde029424d6db912f9835ae40da3ce2a7d57a5893bbecc29aa81ef54da4 "$kernel/sound/soc/qcom/qdsp6/topology.c" |sha256sum -c -
printf '%s  %s\n' 14c6c7577e3b1e7a4b1f7cbd3a8ea3212239e84917a83f9c5f208108818d7013 "$here/pcm-size.patch" | sha256sum -c -
scratch=$(mktemp -d /var/tmp/r56.6-kbuild.XXXXXXXX)
trap 'rm -rf -- "$scratch"' EXIT
mkdir -p "$out/reference" "$out/candidate"
cd "$scratch"
cp -a --reflink=auto "$kernel" linux
cp "$release"/{r56-linux.config,Module.symvers} .
mkdir -p r56.6-voicecall/source
cp "$voice/source"/{r56-csi2-kconfig,marble_voice_gpr.c,marble-voice-uapi.h,marble-voice-kernel.h} r56.6-voicecall/source/
# Restore the one r56 Kconfig declaration absent in this cached source.
python3 - <<'PYCONFIG'
from pathlib import Path
path = Path("linux/drivers/phy/qualcomm/Kconfig")
data = path.read_text()
if "config PHY_QCOM_MIPI_CSI2\n" not in data:
    marker = "config PHY_QCOM_IPQ4019_USB\n"
    assert data.count(marker) == 1
    path.write_text(data.replace(marker, Path("r56.6-voicecall/source/r56-csi2-kconfig").read_text() + marker))
PYCONFIG
mkdir obj module
cp r56-linux.config obj/.config
cp Module.symvers obj/
build=(make -C "$scratch/linux" O="$scratch/obj" ARCH=arm64 LLVM=1 KBUILD_BUILD_VERSION=8-postmarketOS
       "KCFLAGS=-fmacro-prefix-map=$scratch=/var/tmp/r56.6-kbuild.cAe29uJA")
"${build[@]}" -j"$(nproc)" modules_prepare >&2
cmp r56-linux.config obj/.config >&2
printf "%s\n" "r56_config=byte-identical" >&2
cp linux/sound/soc/qcom/common.h .
cp linux/sound/soc/qcom/qdsp6/{q6apm.c,audioreach.c,topology.c,*.h} module/
cp r56.6-voicecall/source/* module/
cd module
printf "%s\n" "obj-m := snd-q6apm.o" "snd-q6apm-y := q6apm.o audioreach.o topology.o marble_voice_gpr.o" > Makefile
python3 - <<'PY'
from pathlib import Path
p = Path("q6apm.c")
s = p.read_text()
s = s.replace("#include \"q6apm.h\"", "#include \"q6apm.h\"\n#include \"marble-voice-kernel.h\"")
needle = "\tif (ret)\n\t\tsnd_soc_unregister_component(dev);\n\n\treturn ret;"
assert s.count(needle) == 1
s = s.replace(needle, "\tif (ret)\n\t\tsnd_soc_unregister_component(dev);\n"
                     "\telse if (marble_voice_attach(gdev))\n"
                     "\t\tdev_warn(dev, \"Marble voice misc registration failed\\n\");\n\n\treturn ret;")
needle = "\tof_platform_depopulate(&gdev->dev);"
assert s.count(needle) == 1
s = s.replace(needle, "\tmarble_voice_detach(gdev);\n" + needle)
needle = "\tresult = data->payload;"
start = s.index("static int apm_callback(")
pos = s.index(needle, start)
s = s[:pos] + "\tif (marble_voice_reply(data))\n\t\treturn 0;\n\n" + s[pos:]
assert s.count("#include \"marble-voice-kernel.h\"") == 1
p.write_text(s)
PY
# External modpost must not be given a duplicate inventory for its own exports.
awk '$3 != "sound/soc/qcom/qdsp6/snd-q6apm"' ../Module.symvers > ../obj/Module.symvers
"${build[@]}" -j"$(nproc)" M="$PWD" modules >&2
llvm-strip -g snd-q6apm.ko
[[ $(modinfo -F vermagic snd-q6apm.ko | xargs) == "7.2.8 SMP preempt mod_unload aarch64" ]]
diff -u <(awk '$3 == "sound/soc/qcom/qdsp6/snd-q6apm" {print $1,$2,$4,$5}' ../Module.symvers | sort) \
        <(awk '{print $1,$2,$4,$5}' Module.symvers | sort) >&2
cp snd-q6apm.ko audioreach.c audioreach.h q6apm.c "$out/reference/"
for entry in .text .rodata .init.text .exit.text;do
    llvm-objcopy --dump-section "$entry=stock$entry" "$voice/build/snd-q6apm.ko" /dev/null
    llvm-objcopy --dump-section "$entry=rebuilt$entry" snd-q6apm.ko /dev/null
    cmp "stock$entry" "rebuilt$entry"
done
echo 'reference_module_text_rodata=identical'
patch -p5 --fuzz=0 --batch < "$here/pcm-size.patch"
printf '\nMODULE_VERSION("r56.pcm-size1");\n' >> q6apm.c
"${build[@]}" -j4 M="$PWD" modules
llvm-strip -g snd-q6apm.ko
[ "$(modinfo -F version snd-q6apm.ko)" = r56.pcm-size1 ]
[ "$(modinfo -F vermagic snd-q6apm.ko |xargs)" = '7.2.8 SMP preempt mod_unload aarch64' ]
diff -u <(llvm-nm --undefined-only "$out/reference/snd-q6apm.ko" |sort) <(llvm-nm --undefined-only snd-q6apm.ko |sort)
diff -u <(awk '$3=="sound/soc/qcom/qdsp6/snd-q6apm"{print $1,$2,$4,$5}' ../Module.symvers |sort) <(awk '{print $1,$2,$4,$5}' Module.symvers|sort)
[ "$(modinfo -F depends "$out/reference/snd-q6apm.ko")" = "$(modinfo -F depends snd-q6apm.ko)" ]
cp snd-q6apm.ko audioreach.c q6apm.c Module.symvers "$out/candidate/"
for dir in reference candidate;do
    (cd "$out/$dir";llvm-objdump -dr snd-q6apm.ko > module.asm;readelf -n snd-q6apm.ko > notes;sha256sum *.ko *.c;modinfo snd-q6apm.ko|grep -E 'version|alias|depends|vermagic|^name:')
done
