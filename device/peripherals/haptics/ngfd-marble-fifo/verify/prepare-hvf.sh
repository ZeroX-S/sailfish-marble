#!/usr/bin/env bash
# Run in Lima after stage-bundle.sh. The guest root is a disposable Stage 1A extract.
set -euo pipefail
base=/var/lib/marble-hadk
build=$base/build-p10-haptics-fix
root=$build/guest
matched=$base/marble-core-pidns
evidence=$build/out
src=$(cd "$(dirname "$0")" && pwd)
release=5.10.245-gki-g992742f9cdcc
rel=lib/modules/$release/extra/marble/qcom-hv-haptics.ko
original=$build/bundle/rollback/$rel
candidate=$build/bundle/payload/$rel
symvers=$base/build-camera-suspend/effective.symvers
install -d "$root/test"
install -m 0755 "$src/guest.sh" "$root/test/init"
install -m 0755 "$evidence/uinput-capture" "$root/test/"
install -m 0644 "$evidence/uinput-marble-test.ko" "$root/test/"
cp -a "$build/bundle" "$root/test/"
(
    sha256sum "$matched/arch/arm64/boot/Image" "$matched/.config" "$symvers" "$original" "$candidate"
    grep -E '^CONFIG_(CFI|LTO|MODVERSIONS|INPUT_UINPUT)' "$matched/.config"
    [[ $(modinfo -F vermagic "$original") == "$(modinfo -F vermagic "$candidate")" ]]
    modinfo "$candidate"
    echo vermagic_mismatches=0
    readelf -sW "$candidate" | grep -E '(__cfi_check$|__cfi_jt_init_module$|__cfi_jt_cleanup_module$)'
    readelf -sW "$original" | grep -E '(__cfi_check$|__cfi_jt_init_module$|__cfi_jt_cleanup_module$)'
    python3 - "$symvers" "$matched/Module.symvers" "$original" "$candidate" <<'PY'
from pathlib import Path
import subprocess
import sys

def imported(module):
    return dict(line.split()[::-1] for line in
                subprocess.check_output(["modprobe", "--dump-modversions", module],
                                        text=True).splitlines())

symbols, kernel, original, patched = sys.argv[1:]
available = {}
for filename in (symbols, kernel):
    for line in Path(filename).read_text().splitlines():
        crc, name, *details = line.split()
        if filename == kernel and details[0] != "vmlinux":
            continue
        if filename == kernel and name in available and crc != available[name]:
            raise SystemExit(f"reference kernel CRC disagreement: {name}")
        available[name] = crc

imports = imported(patched)
assert imports and imports == imported(original)
for name, crc in sorted(imports.items()):
    if available.get(name) != crc:
        raise SystemExit(f"failed CRC match: {name} ({crc} != {available.get(name)})")
    print(f"crc_match {crc} {name}")
print(f"crc_checked={len(imports)} crc_mismatches=0")
PY
    dep=$(mktemp -d "$build/depmod.XXXXXXXX")
    trap 'rm -rf -- "$dep"' EXIT
    cp -a --reflink=auto "$root/lib" "$dep/"
    install -m 644 "$candidate" "$dep/$rel"
    for gate in symbols versions; do
        if [[ $gate == symbols ]]; then opts=(-F "$matched/System.map"); else opts=(-E "$symvers"); fi
        depmod -a -e -b "$dep" "${opts[@]}" "$release" > "$dep/$gate.log" 2>&1
        cat "$dep/$gate.log"
        [[ ! -s $dep/$gate.log ]]
        echo "depmod_${gate}_mismatches=0"
    done
    grep qcom-hv-haptics "$dep/lib/modules/$release/modules.dep"
) > "$evidence/kernel-gate.txt" 2>&1

image=$build/hvf.img
truncate -s 1536M "$image"
mkfs.ext4 -q -F -d "$root" "$image"
zstd -q -f -T2 -3 "$image" -o "$build/hvf.img.zst"
rm "$image"
