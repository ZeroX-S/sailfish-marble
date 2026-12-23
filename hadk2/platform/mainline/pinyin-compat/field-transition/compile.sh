#!/bin/bash
set -euo pipefail
if [ -z "${IN_SDK:-}" ];then
 exec /opt/sailfish-hadk/platform/sdks/sfossdk/sdk-chroot -u builder -m all /usr/bin/env IN_SDK=1 /bin/bash "/parentroot$0" "/parentroot$1"
fi
lock=/home/builder/.sailfish-sdk-build.lock
mkdir "$lock"
d=$(mktemp -d /home/builder/pinyin-check.XXXXXXXX)
trap 'rmdir "$lock"; rm -rf "$d"' EXIT
cp "$(dirname "$0")/test-fields.cpp" "$d/"
cd "$d"
sb2 -t SailfishOS-5.1.0.11-aarch64 /bin/bash -c 'g++ -O2 -Wall -Wextra -Werror -Wno-deprecated-copy -fPIC -std=c++14 test-fields.cpp -o check-fields $(pkg-config --libs --cflags Qt5Qml Qt5Gui Qt5Core)'
cp check-fields "$1/"
