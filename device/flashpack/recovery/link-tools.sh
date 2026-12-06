#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
set -euo pipefail
export LC_ALL=C
cd "${1:?build directory required}"
src=${2:?recovery source required}
out=$PWD/out
archive=$PWD/libarchive-3.7.2
deps=$PWD/sysroot
log=$PWD/link.log
mkdir -p "$out"
for tool in busybox mke2fs e2fsck tar; do test -x "$out/$tool"; done

embed() {
    python3 - "$src/update-binary" "$out" <<'PY'
import hashlib
from pathlib import Path
import sys

script, out = map(Path, sys.argv[1:])
with open("embedded.h", "w") as header:
    for tool in ("busybox", "mke2fs", "e2fsck", "tar"):
        digest = hashlib.sha256((out / tool).read_bytes()).hexdigest()
        print(f'#define {tool.upper()}_SHA "{digest}"', file=header)
    print("static const unsigned char installer_script[] = {", file=header)
    content = script.read_bytes()
    for i in range(0, len(content), 20):
        print("    " + ", ".join(str(b) for b in content[i:i+20]) + ",", file=header)
    print("};", file=header)
PY
}

compile() {
    local output=$1
    shift
    gcc -static -Os -s -Wall -Wextra -Werror \
        -ffunction-sections -fdata-sections -Wl,--gc-sections \
        -I"$PWD" -I"$archive/libarchive" -I"$deps/usr/include" -I"$deps/usr/include/aarch64-linux-gnu" \
        "$src/update-binary.c" "$archive/.libs/libarchive.a" \
        -L"$deps/usr/lib/aarch64-linux-gnu" -lacl -lzstd -lz -lcrypto -pthread -ldl \
        -o "$output" >> "$log" 2>&1
}
: > "$log"
embed
compile "$out/update-binary"
cd "$out"
{
    for tool in busybox mke2fs e2fsck tar update-binary; do
        printf '\n%s\n' "$tool"
        header=$(readelf -hW "$tool")
        programs=$(readelf -lW "$tool")
        dynamic=$(readelf -dW "$tool")
        printf '%s\n%s\n%s\n' "$header" "$programs" "$dynamic"
        grep -Eq 'Machine: +AArch64' <<< "$header"
        if grep -q 'INTERP' <<< "$programs" || grep -q 'NEEDED' <<< "$dynamic"; then exit 1; fi
    done
} > static-elf.txt 2>&1
sha256sum busybox mke2fs e2fsck tar update-binary > SHA256SUMS
