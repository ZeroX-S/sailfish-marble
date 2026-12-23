#!/bin/bash
# Evaluate fragments in a private builder tree. Does not generate a flashable image.
set -euo pipefail
export PATH=/usr/lib/llvm-19/bin:$PATH LC_ALL=C
dest=$(realpath -e "$1")
src=$(realpath -e "$2")
cd "$dest"
test ! -e linux
mkdir reference
cp -a --reflink=auto "$src" linux
python3 - <<'PY'
from pathlib import Path
cfg=Path('linux/drivers/phy/qualcomm/Kconfig')
s=cfg.read_text()
if 'config PHY_QCOM_MIPI_CSI2\n' not in s:
    n='config PHY_QCOM_IPQ4019_USB\n'
    assert s.count(n)==1
    cfg.write_text(s.replace(n,Path('r56-csi2-kconfig').read_text()+n))
PY
cp running-config.log reference/.config
make -C linux O="$dest/reference" LLVM=1 ARCH=arm64 KBUILD_BUILD_VERSION=8-postmarketOS olddefconfig
linux/scripts/diffconfig running-config.log reference/.config > reference.diff
cat reference.diff | head -28
echo baseline_ready
