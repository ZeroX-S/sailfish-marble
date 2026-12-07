#!/usr/bin/env bash
# Build the headless Qt probe for the Recovery HVF audit overlay.
set -euo pipefail
scripts=$(cd -- "$(dirname -- "$0")" && pwd)
output=${1:?usage: build-storage-qml.sh OUTPUT}
stage=$(mktemp "$output.XXXXXX")
trap 'rm -f -- "$stage"' EXIT

limactl shell marble-hadk -- sh -ec '
    sdk=/var/lib/marble-hadk/build-p10-camera-capture/root
    tmp=$(mktemp -d)
    trap "rm -rf -- \"$tmp\"" EXIT
    cd "$tmp"
    cat > probe.cpp
    c++ --sysroot="$sdk" -B"$sdk/usr/lib64/" -O2 -fPIC -std=c++11 -Wall -Wextra -Werror \
        -isystem "$sdk/usr/include/qt5" -isystem "$sdk/usr/include/qt5/QtCore" \
        -isystem "$sdk/usr/include/qt5/QtGui" -isystem "$sdk/usr/include/qt5/QtQml" \
        -L"$sdk/usr/lib64" -Wl,-rpath-link,"$sdk/usr/lib64:$sdk/lib64" \
        probe.cpp -lQt5Qml -lQt5Gui -lQt5Core -o probe
    cat probe
' < "$scripts/verify-storage-qml.cpp" > "$stage"

chmod 0755 "$stage"
mv -f -- "$stage" "$output"
