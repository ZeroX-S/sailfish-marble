#!/usr/bin/env bash
set -euo pipefail

platform=$(cd "$(dirname "$0")" && pwd)
source_dir=$(realpath "${1:?LineageOS AudioReach Graph Services checkout}")
uapi=$(realpath "${2:?Marble audio-kernel include/uapi directory}")
output=$(realpath -m "${3:?new build directory}")
jobs=${4:-2}

[[ "$(uname -m)" == aarch64 ]]
[[ "$jobs" =~ ^[1-9][0-9]*$ ]]
[[ $(git -c safe.directory="$source_dir" -C "$source_dir" rev-parse HEAD) == fddb74e625026e693984ddf47eae9a13727a2f73 ]]
test -r "$uapi/audio/linux/msm_audio.h"

mkdir "$output"
cp -a "$source_dir" "$output/graphservices"
cd "$output/graphservices"
patch -p1 < "$platform/audioreach-acdb-cache-release.patch"
patch -p1 < "$platform/audioreach-ats-libc-strings.patch"
autoreconf -vif

prefix="$output/prefix"
CPPFLAGS="-I$uapi/audio -I$uapi" ./configure --prefix="$prefix" --with-syslog \
    --without-glib --without-cutils --with-dummy_diag --without-ats_transport_tcp_ip
for component in spf ar_osal ar_util acdb gpr gsl; do
    make -C "$component" -j"$jobs" all
    make -C "$component" install
done
make -C acdb/ats -j"$jobs" libats.la
make -C acdb/ats install-libLTLIBRARIES install-pkgconfigDATA
install -m 0644 acdb/ats/api/ats.h "$prefix/include/ats.h"

cc -O2 -Wall -Wextra -Werror -I"$prefix/include" "$platform/probe-audioreach-acdb.c" \
    -L"$prefix/lib" -Wl,-rpath-link,"$prefix/lib" -lacdb -o "$output/probe-audioreach-acdb"
