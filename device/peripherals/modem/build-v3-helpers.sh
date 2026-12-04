#!/bin/sh
set -eu
source=$(CDPATH='' cd -P "$(dirname "$0")" && pwd)
archive=${1:?pass the pinned RMTFS source archive}
qrtr=${2:?pass the matched QRTR build prefix}
out=${3:?pass an output directory}
[ "$(uname -m)" = aarch64 ]
[ "$(sha256sum "$archive" | cut -d' ' -f1)" = 23b7089a4300468c8c081329add68a32ab477961f4a20b33567ccbad552e5e08 ]
[ "$(sha256sum "$qrtr/lib/libqrtr.so.1" | cut -d' ' -f1)" = 8fc18ff47c3e8afbc83977c24cf4c11f33d113ebcd3cf45164512b81bb2c9b52 ]
mkdir -p "$out"
build=$(mktemp -d "$out/.rmtfs.XXXXXX")
trap 'rm -rf "$build"' 0
trap 'exit 1' HUP INT TERM
tar -xf "$archive" -C "$build"
patch --batch --fuzz=0 -d "$build" -p1 < "$source/rmtfs-v3.patch"
cc -O2 -Wall -I"$qrtr/include" \
    "$build/qmi_rmtfs.c" "$build/rmtfs.c" "$build/rproc.c" \
    "$build/sharedmem.c" "$build/storage.c" "$build/util.c" \
    -L"$qrtr/lib" -lqrtr -ludev -lpthread -o "$out/rmtfs"
for helper in enter-shadow enter-tftp dms-offline-reason; do
    cc -O2 -Wall -Wextra -Werror -static "$source/$helper.c" -o "$out/$helper"
done
cc -O2 -Wall -Wextra -Werror -static "$source/radio-property-service.c" -o "$out/radio-properties"
strip "$out/rmtfs" "$out/enter-shadow" "$out/enter-tftp" "$out/dms-offline-reason" "$out/radio-properties"
