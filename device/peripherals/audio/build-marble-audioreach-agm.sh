#!/usr/bin/env bash
set -euo pipefail

platform=$(cd "$(dirname "$0")" && pwd)
agm=$(realpath "${1:?LineageOS Audio Graph Manager checkout}")
pal=$(realpath "${2:?matching LineageOS PAL checkout}")
tiny=$(realpath "${3:?matching LineageOS external/tinyalsa checkout}")
graph=$(realpath "${4:?built AudioReach Graph Services prefix}")
uapi=$(realpath "${5:?Marble audio-kernel include/uapi directory}")
output=$(realpath -m "${6:?new build directory}")
jobs=${7:-2}

[[ "$(uname -m)" == aarch64 ]]
[[ "$jobs" =~ ^[1-9][0-9]*$ ]]
[[ $(git -c safe.directory="$agm" -C "$agm" rev-parse HEAD) == 9b860b3fcda5077be88d0b387f992b964ae8764d ]]
[[ $(git -c safe.directory="$pal" -C "$pal" rev-parse HEAD) == 16bdaec8f60d02bb4b5c6f2cc82344331aff4fcc ]]
[[ $(git -c safe.directory="$tiny" -C "$tiny" rev-parse HEAD) == d0c94b832dfb3062bf15d9baaf64123fc670b06c ]]
test -r "$pal/session/inc/kvh2xml.h"
test -r "$graph/lib/libats.so"

mkdir "$output"
cp -a "$agm" "$output/agm"
tiny_prefix="$output/prefix-tinyalsa"
install -d "$tiny_prefix/include/tinyalsa" "$tiny_prefix/lib"
install -m 0644 "$tiny/include/tinyalsa/"*.h "$tiny_prefix/include/tinyalsa/"
cc -O2 -fPIC -shared -Wl,-soname,libtinyalsa.so -Wl,--no-undefined -I"$tiny_prefix/include" \
    "$tiny/"{mixer,mixer_hw,mixer_plugin,pcm,pcm_hw,pcm_plugin,snd_utils}.c \
    -ldl -o "$tiny_prefix/lib/libtinyalsa.so"

cd "$output/agm"
patch -p1 < "$platform/audioreach-agm-linux-syslog.patch"
autoreconf -vif
prefix="$output/prefix"
export PKG_CONFIG=${PKG_CONFIG:-$(command -v pkg-config)}
export PKG_CONFIG_PATH="$graph/lib/pkgconfig${PKG_CONFIG_PATH:+:$PKG_CONFIG_PATH}"
export MMHEADERS_CFLAGS="-I$uapi/audio -I$uapi -I$pal/session/inc"
export MMHEADERS_LIBS=' '
export CPPFLAGS="-I$graph/include -I$graph/include/spf -I$tiny_prefix/include"
export LDFLAGS="-L$graph/lib -L$tiny_prefix/lib -Wl,-rpath-link,$graph/lib -Wl,-rpath-link,$tiny_prefix/lib -Wl,--no-undefined"
./configure --prefix="$prefix" --with-syslog --with-agm_no_ipc --without-glib
make -C service -j"$jobs" all
make -C service install-libLTLIBRARIES install-pkgconfigDATA
install -d "$prefix/include/agm"
install -m 0644 service/inc/public/agm/*.h "$prefix/include/agm/"

cc -O2 -fPIC -shared -Wl,-soname,libsndcardparser.so -Wl,--no-undefined \
    -DCARD_DEF_FILE='"/etc/card-defs.xml"' -include limits.h \
    -Isnd_parser/inc -Iservice/inc/public snd_parser/src/snd-card-parser.c \
    -lexpat -pthread -o "$prefix/lib/libsndcardparser.so"
for kind in mixer pcm; do
    library="libagm_${kind}_plugin.so"
    cc -O2 -fPIC -shared -Wl,-soname,"$library" -Wl,--no-undefined \
        '-D__unused=__attribute__((unused))' -DLINUX_ENABLED -DAGM_NO_IPC -DAGM_USE_SYSLOG \
        -I"$tiny_prefix/include" -I"$graph/include" -I"$uapi" -I"$uapi/audio" \
        -Isnd_parser/inc -Iservice/inc/public "plugins/tinyalsa/src/agm_${kind}_plugin.c" \
        -L"$prefix/lib" -L"$tiny_prefix/lib" -Wl,-rpath-link,"$graph/lib" \
        -ltinyalsa -lsndcardparser -lagm -pthread -o "$prefix/lib/$library"
done
cc -O2 -Wall -Wextra -Werror "$platform/probe-audioreach-agm.c" -ldl -o "$output/probe-audioreach-agm"
