#!/bin/bash
# Run with an exported 9ae39989 KGSL tree. Never use this to install modules.
set -euo pipefail
export LC_ALL=C PATH=/usr/lib/llvm-19/bin:$PATH
here=$(cd -- "$(dirname -- "$0")" && pwd)
release=$(realpath -e "$1")
kernel=$(realpath -e "$2")
original=$(realpath -e "$3")
out=$(realpath -m "$4")
[ ! -e "$out" ]
[ "$(uname -m)" = aarch64 ]
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
mkdir "$out"
cd "$work"
cp -a "$original" driver
cp -a --reflink=auto "$kernel" linux
mkdir obj
cp "$release"/r56-linux.config obj/.config
cp "$release"/Module.symvers obj/
sha256sum -c <<'SUMS'
441fda1b9d42630f7e5097bf7c4e53f86d7994ab36ce021829a2c36b2d0d5cf2  obj/.config
974636622debee1d29d8aa1b7d5527ac6fb42383d941e1058d66e6a5c530f064  obj/Module.symvers
SUMS
python3 - "$release" <<'PY'
from pathlib import Path
import sys
cfg = Path('linux/drivers/phy/qualcomm/Kconfig')
s = cfg.read_text()
if "config PHY_QCOM_MIPI_CSI2\n" not in s:
    needle = "config PHY_QCOM_IPQ4019_USB\n"
    assert s.count(needle) == 1
    cfg.write_text(s.replace(needle, (Path(sys.argv[1])/'r56.6-voicecall/source/r56-csi2-kconfig').read_text()+needle))
PY
build=(make -C "$work/linux" O="$work/obj" ARCH=arm64 LLVM=1 KBUILD_BUILD_VERSION=8-postmarketOS)
"${build[@]}" -j4 modules_prepare
cmp obj/.config "$release/r56-linux.config"
for patch in "$here"/../000[123]-*.patch; do patch -d driver -p1 --batch --fuzz=0 < "$patch"; done
build_module() {
    "${build[@]}" -j4 M="$work/driver" KERNEL_SRC="$work/linux" CONFIG_QCOM_KGSL=m modules
    llvm-strip -g driver/msm_kgsl.ko -o "$out/$1.ko"
    llvm-objdump -dr --disassemble-symbols=kgsl_open,kgsl_release "$out/$1.ko" > "$out/$1.asm"
    llvm-nm --undefined-only "$out/$1.ko" |awk '{print $NF}'|sort -u > "$out/$1.imports"
    comm -23 "$out/$1.imports" <(awk '{print $2}' obj/Module.symvers|sort -u) > "$out/$1.unresolved"
    [ ! -s "$out/$1.unresolved" ]
    [ "$(modinfo -F vermagic "$out/$1.ko"|xargs)" = '7.2.8 SMP preempt mod_unload aarch64' ]
    cp driver/kgsl.c "$out/$1.c"
    sha256sum "$out/$1.ko"
}
build_module reference
patch -d driver -p1 --fuzz=0 --batch < "$here/0004-balance-open-error.patch"
build_module candidate
cmp <(modinfo -F depends "$out/reference.ko") <(modinfo -F depends "$out/candidate.ko")
echo 'kgsl_open_build=ready|installed=no|loaded=no'
