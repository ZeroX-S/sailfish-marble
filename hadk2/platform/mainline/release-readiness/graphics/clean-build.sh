#!/bin/bash
export COPYFILE_DISABLE=1
# Standalone builder. Run from the repo root on the Mac. All new files
# stay below the fresh output and an isolated native AArch64 Lima directory.
set -euo pipefail
umask 077
rel=platforms/xiaomi/marble-sailfish
g=$rel/mainline/release-readiness/graphics
src=work/marble/native-basics-20261203
dest=${1:?new output directory}
[ ! -e "$dest" ] && [ ! -L "$dest" ] ||exit 2
mkdir -m700 "$dest"
d=$(limactl shell marble-hadk -- mktemp -d /var/tmp/marble-kabi.XXXXXXXX)
[[ "$d" =~ ^/var/tmp/marble-kabi[.][0-9a-zA-Z]+$ ]]
d=$d/frames
printf '%s\n' "$d" > "$dest/builder"
files=(build.sh frames.c wayland-test.c build-wayland.sh qt-server.inc qt-window.cpp build-qt.sh alpha-build.py)
COPYFILE_DISABLE=1 tar --exclude='._*' --exclude='.DS_Store' --no-xattrs -cf - -C "$g" "${files[@]}" |limactl shell marble-hadk -- bash -c "mkdir -p '$d/turnip' '$d/mesa';tar -C '$d' -xf -"
COPYFILE_DISABLE=1 tar --exclude='._*' --exclude='.DS_Store' --no-xattrs -cf - -C "$g" full-stack.sh package.sh turnip-ccu-br.patch turnip-raw-br.patch patches.sha256 check-generation.py \
 -C "$rel" mesa-wayland-kopper-no-render-node.patch -C "$src" mesa-26.1.0-verified.tar.xz meson-1.7.2-py3-none-any.whl \
 |limactl shell marble-hadk -- tar -C "$d/turnip" -xf -
limactl shell marble-hadk -- bash -s "$d" <<'BUILDER' > "$dest/builder.log" 2>&1
set -euo pipefail
cd "$1"
[ "$(uname -m)" = aarch64 ]
sudo -n cat /var/lib/marble-hadk/marble-proper-v1/rootfs/marble-gpu/lib/libvulkan.so.1 >mesa/libvulkan.so.1
bash build.sh
bash build-wayland.sh
bash build-qt.sh
python3 -B alpha-build.py alpha
(cd alpha;bash ../build-qt.sh;mv qt-window ../alpha-window;mv qt-server ../alpha-server)
cd turnip
mv mesa-26.1.0-verified.tar.xz mesa.tar.xz
mv meson-1.7.2-py3-none-any.whl meson.whl
for n in 4 5;do
 bash full-stack.sh "stack$n" > "stack$n.log" 2>&1
 bash package.sh "stack$n" "rpm$n" > "package$n.log" 2>&1
done
diff -qr rpm4 rpm5
python3 -B check-generation.py stack4 stack5 >stable.json
python3 -B -c 'import json;v=json.load(open("stable.json"));assert v["inputs"]>1000 and not v["changed"] and not v["differing_libraries"]'
BUILDER
limactl shell marble-hadk -- tar -C "$d" -cf - frames qt-window qt-server alpha-window alpha-server wayland-test \
 -C "$d/turnip" rpm4 rpm5 stack4.log stack5.log stable.json package4.log package5.log |tar -C "$dest" -xf -
python3 -B "$g/bundle-runtime.py" "$dest" "$dest/rpm4" --alpha > "$dest/runtime2.sha256"
python3 -B - "$g" "$dest" <<'PY'
from pathlib import Path
import sys,json
g,d=map(Path,sys.argv[1:])
pins=json.loads((g/'release2.json').read_text())
for file,key in [(d/'runtime2.sha256','archive'),(d/'rpm4/SHA256SUMS','rpm')]:
    if file.read_text().split()[0]!=pins[key]:raise SystemExit(f'Different {key} from the recorded release. Review results in {d}.')
print('private_renderer_build=pass|clean_builds=2|input_checksums=verified')
PY
