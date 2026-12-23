#!/bin/bash
# Create a source-only overlay and external kbuild inputs in a separate tree.
# Never touch an active image build or reuse an existing object.
set -euo pipefail
export LC_ALL=C PATH=/usr/lib/llvm-19/bin:$PATH GIT_CEILING_DIRECTORIES="$PWD"
ws=$PWD
src=$ws/sources
cmp rebuild/board.sha256 sources/board.sha256
(cd sources;sha256sum -c --quiet board.sha256)
[ ! -e board ] && [ ! -e board-stage ] || exit 3
mkdir board-stage
cd board-stage
mkdir -p overlay external/{rear,front,goodix,snapshot,focus,board,kgsl}
# Overlay only files that differ from the known r56 base. Compile the affected
# core files in-tree after the initial build, including all users of phy.h.
for p in "$src"/patches/0001-*.patch;do
 while read -r f; do
  case "$f" in include/linux/phy/phy.h|drivers/phy/qualcomm/*|drivers/media/platform/qcom/camss/*|sound/soc/codecs/lpass-tx-macro.c) ;; *) exit 8;;esac
  (cd "$ws/linux";cp --parents "$f" "$ws/board-stage/overlay/")
 done < <(awk '/^--- a\// {sub(/^a\//,"",$2);print $2}' "$p")
 git -C overlay apply --check "$p"
 git -C overlay apply --whitespace=nowarn "$p"
done
mkdir -p overlay/sound/soc
cp -R "$src/audio/." overlay/sound/soc/
cp "$ws/linux/sound/soc/qcom/qdsp6/Makefile" overlay/sound/soc/qcom/qdsp6/
python3 - <<'PY'
from pathlib import Path
p=Path('overlay/sound/soc/qcom/qdsp6/Makefile')
s=p.read_text()
line='snd-q6apm-y := q6apm.o audioreach.o topology.o'
assert s.count(line)==1
p.write_text(s.replace(line,line+' marble_voice_gpr.o'))
PY
(cd "$ws/linux/sound/soc/qcom/qdsp6";sha256sum -c - <<'SUM'
28185888ceba34671c5c12283efabfdd87b86a8f5148d70ce1e1a5214ddadde6  q6apm.h
b8f05122ceb6d4da3c9f1e906beb522e4d773fd7561f924260d6bf87e6249743  audioreach.h
d18944ff33c97b4fd583915652191c94dfe0b065ecd0f09c452d8948e1fcc482  q6prm.h
e5495fde029424d6db912f9835ae40da3ce2a7d57a5893bbecc29aa81ef54da4  topology.c
SUM
)
(cd overlay;find . -type f -print0|sort -z|xargs -0 sha256sum >../overlay.sha256)
(cd overlay/sound/soc;for f in $(cd "$src/audio";find . -type f);do cmp "$src/audio/$f" "$f";done)
grep -h '^MODULE_VERSION' overlay/sound/soc/{codecs/aw88261.c,qcom/sc8280xp.c,qcom/qdsp6/{q6apm.c,q6apm-dai.c,q6apm-lpass-dais.c,q6prm-clocks.c}}
for f in rear front board goodix focus;do cp -a "$src/$f/." "external/$f/";done
cp "$ws/linux/drivers/media/i2c/dw9768.c" external/focus/
patch --batch --fuzz=0 -d external/rear -p2 < "$src/patches/0002-ov64b40-publish-cphy-route.patch"
patch --batch --fuzz=0 -d external/rear -p2 < "$src/patches/ov64b40-bounded-warm-start.patch"
cmp external/rear/ov64b40-registers.h "$src/rear/ov64b40-registers.h"
printf 'obj-m += ov64b40.o\n' >external/rear/Makefile
printf 'obj-m += s5k3p9sp04.o\n' >external/front/Makefile
printf 'obj-m += marble-btpower.o marble-nci.o marble_wlan_state.o marble_snd_card_state.o\n' >external/board/Makefile
(cd external/focus
dtc -@ -I dts -O dtb -o marble-focus.dtbo marble-focus.dts
fdtput -r marble-focus.dtbo /__symbols__
python3 - <<'PY'
from pathlib import Path
data=Path('marble-focus.dtbo').read_bytes()
Path('marble-focus-blob.h').write_text('static const unsigned char marble_focus_blob[] __aligned(8) = {\n'+','.join(f'0x{x:02x}' for x in data)+'\n};\n')
PY
)
grep -Fq 'blk_mode_t origin_mode = BLK_OPEN_READ;' "$ws/linux/drivers/md/dm-snap.c"
cp "$ws/linux/drivers/md/"{dm-snap.c,dm-snap-transient.c,dm-snap-persistent.c,dm-exception-store.c,*.h} external/snapshot/
printf '%s\n' 'obj-m := dm-snapshot.o' 'dm-snapshot-y := dm-snap.o dm-exception-store.o dm-snap-transient.o dm-snap-persistent.o' >external/snapshot/Makefile
tar --no-same-owner -C external/kgsl -xf "$src/kgsl.tar"
for p in "$src"/kgsl-patches/*.patch;do
 git -C external/kgsl apply --check "$p"
 git -C external/kgsl apply "$p"
done
[ -z "$(find external -name '*.ko*' -o -name '*.o')" ]
(cd external;find . -type f -print0|sort -z|xargs -0 sha256sum > ../external.sha256)
cd "$ws"
mv board-stage board
printf 'stage=ready|inputs=%s|overlay=%s|external=%s\n' "$(wc -l <sources/board.sha256)" "$(wc -l <board/overlay.sha256)" "$(wc -l <board/external.sha256)"
