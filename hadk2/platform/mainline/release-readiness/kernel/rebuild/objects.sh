#!/bin/bash
# Compile board-specific objects with the new config in a separate scratch
# tree. This does not replace full modpost, symbol CRC checks or device tests.
set -euo pipefail
export LC_ALL=C PATH=/usr/lib/llvm-19/bin:$PATH GIT_CEILING_DIRECTORIES="$PWD"
export KBUILD_BUILD_TIMESTAMP='Mon Dec  1 00:00:00 UTC 2026'
export KBUILD_BUILD_USER=marble KBUILD_BUILD_HOST=marble-hadk LOCALVERSION=-marble-hadk1
ws=$PWD
(cd board/overlay;sha256sum -c --quiet ../overlay.sha256)
(cd board/external;sha256sum -c --quiet ../external.sha256)
if [ ! -e object-work ];then
 mkdir object-work
 cp -a --reflink=auto linux object-work/
 cp -a board/external object-work/
 cp -a board/overlay/. object-work/linux/
 mkdir object-work/obj
 cp new-abi/.config object-work/obj/
fi
cd object-work
(cd linux;sha256sum -c --quiet "$ws/board/overlay.sha256")
(cd external;sha256sum -c --quiet "$ws/board/external.sha256")
b=(make -C "$PWD/linux" O="$PWD/obj" ARCH=arm64 LLVM=1 KBUILD_BUILD_VERSION=8-postmarketOS -j2)
"${b[@]}" modules_prepare
linux/scripts/diffconfig "$ws/new-abi/.config" obj/.config > config.diff
[ ! -s config.diff ]
[ "$(cat obj/include/config/kernel.release)" = 7.2.8-marble-hadk1 ]
targets=(drivers/media/platform/qcom/camss/qcom-camss.o drivers/phy/qualcomm/phy-qcom-mipi-csi2.o
 sound/soc/codecs/{snd-soc-aw88261,snd-soc-lpass-tx-macro}.o sound/soc/qcom/snd-soc-sc8280xp.o
 sound/soc/qcom/qdsp6/{snd-q6apm,q6apm-dai,q6apm-lpass-dais,q6prm-clocks}.o
 drivers/firmware/qcom/qcom_scm.o drivers/media/platform/qcom/iris/qcom-iris.o)
"${b[@]}" "${targets[@]}"
all=()
for f in "${targets[@]}"; do all+=("obj/$f"); done
egroup(){
 local group=$1;shift
 local dir="$PWD/external/$group"
 local settings=()
 if [ "$group" = kgsl ];then settings+=("KERNEL_SRC=$PWD/linux" CONFIG_QCOM_KGSL=m);fi
 "${b[@]}" M="$dir" "${settings[@]}" "$@"
 for f in "$@";do all+=("external/$group/$f");done
}
egroup board marble-btpower.o marble-nci.o marble_wlan_state.o marble_snd_card_state.o
egroup rear ov64b40.o
egroup front s5k3p9sp04.o
egroup focus dw9768.o marble-focus-overlay.o
egroup goodix goodix_fp.o
egroup snapshot dm-snapshot.o
egroup kgsl msm_kgsl.o
for f in "${all[@]}";do
 [ -s "$f" ]; llvm-readelf -h "$f" |grep -E 'Machine:.*AArch64' >/dev/null
done
sha256sum "${all[@]}" > objects.sha256
echo "board_objects=pass|arm64=${#all[@]}|kernel=$(cat obj/include/config/kernel.release)"
