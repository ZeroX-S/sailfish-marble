#!/bin/bash
# Same O= layout and paths as the historical r56 build. Never touch an
# existing checkout. Only the isolated module is produced, no image.
set -euo pipefail
export MAKEFLAGS=-j1 OMP_NUM_THREADS=1 OMP_THREAD_LIMIT=1 ZSTD_NBTHREADS=1 RPM_BUILD_NCPUS=1
export PATH=/usr/lib/llvm-19/bin:$PATH LC_ALL=C
export KBUILD_BUILD_TIMESTAMP='Mon Dec  1 00:00:00 UTC 2026'
export KBUILD_BUILD_USER=marble KBUILD_BUILD_HOST=marble-hadk
scratch=$PWD
review=$(realpath -e "$1")
dev=drivers/media/platform/qcom/iris
echo "974636622debee1d29d8aa1b7d5527ac6fb42383d941e1058d66e6a5c530f064  Module.symvers"|sha256sum -c -
k=/var/tmp/marble-r56.VsVLr1uA
mkdir -m700 "$k" || exit 4
trap 'rm -rf -- "$k"' EXIT
export GIT_CEILING_DIRECTORIES="$k"
cp -a --reflink=auto "$review/linux" "$k/linux-7.2.8"
mkdir "$k/obj"
cp "$review/running-config.log" "$k/obj/.config"
cat > "$k/modpost-paired" <<'INNER'
#!/bin/sh
set -eu
exec scripts/mod/modpost -i "$PAIRED_SYMVERS" "$@"
INNER
chmod 755 "$k/modpost-paired"
export PAIRED_SYMVERS="$scratch/Module.symvers"
build=(make -s -C "$k/linux-7.2.8" O="$k/obj" ARCH=arm64 LLVM=1 KBUILD_BUILD_VERSION=8-postmarketOS)
"${build[@]}" -j1 modules_prepare
"$k/linux-7.2.8/scripts/diffconfig" "$review/running-config.log" "$k/obj/.config" >r56.diff
[ ! -s r56.diff ]
for version in control-r56 candidate-r56;do
 if [ "$version" = candidate-r56 ];then patch --fuzz=0 -p1 --batch -d "$k/linux-7.2.8" < 0001-iris-vpu20-properties.patch;fi
 "${build[@]}" -j1 MODPOST="$k/modpost-paired" "$dev/qcom-iris.ko"
 llvm-strip -g "$k/obj/$dev/qcom-iris.ko" -o "$version.ko"
 sha256sum "$version.ko"
 llvm-readelf -n "$version.ko"|grep 'Build ID'
 diff -u <(llvm-nm -u release.ko|sort) <(llvm-nm -u "$version.ko"|sort)
 diff -u <(modinfo release.ko|tail -n+2) <(modinfo "$version.ko"|tail -n+2)
done
python3 - <<'PY'
from elftools.elf.elffile import ELFFile
from pathlib import Path
def read(p):
    with open(p+'.ko','rb') as f:
        return {s.name:s.data() for s in ELFFile(f).iter_sections()}
a,b,c=[read(f) for f in ('release','control-r56','candidate-r56')]
print('control_section_differences', [k for k in a.keys()|b.keys() if a.get(k)!=b.get(k)])
print('same_file=',Path('release.ko').read_bytes()==Path('control-r56.ko').read_bytes())
assert all(a[k]==b[k] for k in a if k!='.note.gnu.build-id')
assert all(a[k]!=c[k] for k in ['.text','.rodata'])
print('candidate_and_control_imports_match=pass')
PY
