#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail
here=$(cd -- "$(dirname -- "$0")" && pwd)
kernel=$(realpath -e -- "${1:?prepared native 7.2.8 kernel}")
original=$(realpath -e -- "${2:?R56.1 sensor source directory}")
route=$(realpath -e -- "${3:?R56.4 optional-route patch}")
out=$(realpath -m -- "${4:?output directory}")
[ "$(make -s -C "$kernel" LLVM=-19 kernelrelease)" = 7.2.8 ]
printf '%s  %s\n' \
 37ff5367d5fe09cb308d96edf8708cc7e7ccf72d839efc7460aeca886503fc4b "$original/marble-sensor.h" \
 c92599f7226d46a86102837fc9599bd32275073aa914de707c3f0ee6b86ebe21 "$original/ov64b40.c" \
 56d616111512f4fcb3293c4b78ef4d5dba500facc5a43dd42a15eb73360c0d8e "$original/ov64b40-registers.h" \
 867f361aa4e94d7ac132067b3111cc06ad7a35e1b10711859c68548d387e51c6 "$route" | sha256sum -c --strict
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
cp "$original/marble-sensor.h" "$original/ov64b40.c" "$original/ov64b40-registers.h" "$work/"
patch --batch --forward -p2 -d "$work" < "$route"
patch --batch --forward -p2 -d "$work" < "$here/ov64b40-bounded-warm-start.patch"
cmp "$original/ov64b40-registers.h" "$work/ov64b40-registers.h"
printf 'obj-m += ov64b40.o\n' > "$work/Makefile"
make -C "$kernel" M="$work" LLVM=-19 modules
[ "$(modinfo -F vermagic "$work/ov64b40.ko")" = '7.2.8 SMP preempt mod_unload aarch64' ]
mkdir -p -- "$out"
install -m644 "$work/ov64b40.ko" "$out/ov64b40.ko"
llvm-nm-19 -u "$work/ov64b40.ko" > "$out/ov64b40-imports.txt"
sha256sum "$out/ov64b40.ko"
