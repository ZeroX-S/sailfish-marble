#!/bin/sh
set -eu
source=$(CDPATH='' cd -P "$(dirname "$0")" && pwd)
out=${1:?pass an output directory}
[ "$(uname -m)" = aarch64 ]
mkdir -p "$out"
cc -O2 -Wall -Wextra -Werror -static "$source/enter-tftp.c" -o "$out/enter-tftp"
# Use only public Bionic imports. No host libc, ELF interpreter or start files.
cc -O2 -Wall -Wextra -Werror -U_FORTIFY_SOURCE -fPIC -fno-stack-protector -nostdlib -shared \
    -mbranch-protection=standard -Wl,-z,relro,-z,now \
    "$source/tftp-observe.c" -o "$out/tftp-observe.so"
strip "$out/enter-tftp" "$out/tftp-observe.so"
