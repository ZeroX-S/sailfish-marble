#!/bin/bash
# Build the synthetic-only V4L2 M2M probes in the ARM64 builder.
set -euo pipefail
out=$1
mkdir -p "$out"
for src in iris-encode iris-decode;do
 gcc -O2 -Werror -Wall -Wextra -static -D_FORTIFY_SOURCE=2 -fstack-protector-strong -o "$out/$src" "$src.c"
done
cp fixture.h264-framed "$out/"
(cd "$out";sha256sum iris-* fixture.h264-framed > SHA256SUMS;cat SHA256SUMS)
