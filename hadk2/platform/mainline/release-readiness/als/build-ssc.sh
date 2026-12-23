#!/bin/bash
set -euo pipefail
[ "$(uname -m)" = aarch64 ]
cc -O2 -Wall -Wextra -Werror -Isrc ssc-lux.c -Llib -l:libssc.so.1 -Wl,-rpath-link,"$PWD/lib" $(pkg-config --cflags --libs gio-2.0) -o ssc-lux
LD_LIBRARY_PATH="$PWD/lib" ldd ./ssc-lux
sha256sum lib/* ssc-lux > ssc.sha256
