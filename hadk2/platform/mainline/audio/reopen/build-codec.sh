#!/bin/bash
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
kernel=$(realpath -e "$1"); baseline=$(realpath -e "$2"); out=$(realpath -m "$3")
[ ! -e "$out" ]
printf '%s  %s\n' 974636622debee1d29d8aa1b7d5527ac6fb42383d941e1058d66e6a5c530f064 "$kernel/Module.symvers" 6d83f96041c034a674397aea9ebfe39a74cc283b64a1ae7a8578a6cc3aced3f2 "$kernel/.config"|sha256sum -c -
work=$(mktemp -d);trap 'rm -rf "$work"' EXIT
python3 "$here/../v9-lifecycle/apply-v9-codec.py" "$baseline" "$work/source"
patch -d "$work/source" -p1 --fuzz=0 < "$here/top-media.patch"
mkdir "$work/source/aw88395";cp "$kernel"/sound/soc/codecs/aw88395/*.h "$work/source/aw88395/"
printf 'obj-m += snd-soc-aw88261.o\nsnd-soc-aw88261-y := aw88261.o\n' > "$work/source/Makefile"
make -C "$kernel" M="$work/source" LLVM=-19 W=1 "KCFLAGS=-ffile-prefix-map=$work/source=/usr/src/marble-v9-lifecycle" modules
[ "$(modinfo -F version "$work/source/snd-soc-aw88261.ko")" = r56.aw88263s5-uls ]
[ "$(modinfo -F vermagic "$work/source/snd-soc-aw88261.ko")" = '7.2.8 SMP preempt mod_unload aarch64' ]
mkdir "$out";cp "$work/source"/{snd-soc-aw88261.ko,aw88261.c,aw88261.h,aw88263s-lifecycle.h,aw88263s-v9-registers.h,aw88263s-v9-gpio.h,aw88263s-v9-pid2032.h} "$out/"
sha256sum "$out"/*
