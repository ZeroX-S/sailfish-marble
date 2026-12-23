#!/bin/bash
# Build through native9 in the same private kbuild tree, then change only the
# endpoint encoder. No module is loaded. No source tree is modified.
set -euo pipefail
here=$(cd -- "$(dirname -- "$0")" && pwd)
prev=$(realpath -e "$here/../v9-shmem")
release=$(realpath -e "$1")
out=$(realpath -m "$2")
kernel=$(realpath -e "$3")
printf '%s  %s\n' \
 e4508e919468d025b8a20b61b903caf1d4bbb6a5f5e5580e8039491b45a9a9da "$prev/build-dsp.sh" \
 9c5f4e3c6d5cd734cf3183ef90f6522f4a7a6d3d5c9ee7a5c646438c6b5962f0 "$here/tdm-endpoint.patch" | sha256sum -c -
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
cp "$prev"/{build-dsp.sh,pcm-size.patch} "$here/tdm-endpoint.patch" "$tmp/"
# The pinned script leaves the working directory inside its disposable module,
# and cleans that tree on EXIT. Extend the build before its own cleanup.
cat >> "$tmp/build-dsp.sh" <<'BUILD'

printf '%s  %s\n' \
 62770111afafddc313c841d8672d0b4d132a907de3e588225c8cadb52a524683 audioreach.c \
 ec019dd8dfb350dbd3e4406fc776b790fa1032f9b27d774835503d48b67b45ba q6apm.c | sha256sum -c -
mkdir "$out/endpoint"
patch -p1 --fuzz=0 --batch < "$here/tdm-endpoint.patch"
sed -i 's/^MODULE_VERSION("r56.pcm-size1");$/MODULE_VERSION("r56.tdm-line1");/' q6apm.c
"${build[@]}" -j4 M="$PWD" modules
llvm-strip -g snd-q6apm.ko
[ "$(modinfo -F version snd-q6apm.ko)" = r56.tdm-line1 ]
[ "$(modinfo -F vermagic snd-q6apm.ko |xargs)" = '7.2.8 SMP preempt mod_unload aarch64' ]
[ "$(modinfo -F depends snd-q6apm.ko)" = "$(modinfo -F depends "$out/candidate/snd-q6apm.ko")" ]
diff -u <(awk '{print $1,$2,$4,$5}' "$out/candidate/Module.symvers"|sort) <(awk '{print $1,$2,$4,$5}' Module.symvers|sort)
cp snd-q6apm.ko audioreach.c q6apm.c Module.symvers "$out/endpoint/"
cd "$out/endpoint"
llvm-objdump -dr snd-q6apm.ko > module.asm
readelf -n snd-q6apm.ko > notes
llvm-nm --undefined-only snd-q6apm.ko | awk '{print $NF}' | sort > imports
llvm-nm --undefined-only ../candidate/snd-q6apm.ko | awk '{print $NF}' | sort > previous-imports
comm -13 previous-imports imports > new-imports
comm -23 previous-imports imports > removed-imports
[ ! -s removed-imports ]
if grep -Ev '^(_dev_info|param_get_uint|param_set_uint_minmax)$' new-imports; then exit 1; fi
comm -23 imports <(awk '{print $2}' "$release/Module.symvers" | sort -u) > unresolved
[ ! -s unresolved ]
modinfo snd-q6apm.ko | grep -E 'version|alias|depends|vermagic|^name:|^parm:'
sha256sum *.ko *.c
BUILD
bash "$tmp/build-dsp.sh" "$release" "$out" "$kernel"
