#!/bin/sh
set -eu
source=$(CDPATH='' cd -P "$(dirname "$0")" && pwd)
out=${1:?pass an output directory}
"$source/build-v4-helpers.sh" "$out"
cc -O2 -Wall -Wextra -Werror -static "$source/enter-tee.c" -o "$out/enter-tee"
strip "$out/enter-tee"
