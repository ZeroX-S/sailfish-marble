#!/bin/bash
# Read only archived calibration data in the ARM64 builder.
set -euo pipefail
cd -- "$(dirname -- "$0")"
limactl shell marble-hadk -- bash -c '
    set -euo pipefail
    base=/var/lib/marble-hadk
    root=$base/build-modem-gnss-v2/install-root
    export LD_LIBRARY_PATH=$root/usr/lib64/marble-audioreach
    inc=$base/sfos-5322/rootfs/tmp/marble-audioreach/repro-graph/prefix/include
    data=$root/etc/acdbdata/ukee_mtp
    echo "c4b933c5fcfee74ef7b22736b3f4c2a27dacd651af9df5defdca0e34a533a06f  $LD_LIBRARY_PATH/libacdb.so
dbc60be1796963bea9c6ef29ac472f47ebc01b9c7ca8dfae9cb617df1b8c4349  $data/Forte_acdb_cal.acdb
917813f84c9c050b728a6c859505c3f2f5bff3babcdd48c4feafe7218690e916  $data/Forte_workspaceFileXml.qwsp" | sha256sum -c - >&2
    scratch=$(mktemp -d /tmp/marble-tdm.XXXXXXXX)
    trap '\''rm -rf -- "$scratch"'\'' EXIT
    cc -x c -std=gnu11 -Wall -Wextra -Werror -I"$inc" - -x none \
        -L"$LD_LIBRARY_PATH" -Wl,-rpath-link,"$LD_LIBRARY_PATH" -lacdb -o "$scratch/inspect"
    "$scratch/inspect" "$data/Forte_acdb_cal.acdb" "$data/Forte_workspaceFileXml.qwsp"
' < media-acdb.c
