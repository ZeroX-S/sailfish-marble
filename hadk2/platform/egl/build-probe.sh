#!/usr/bin/env bash
export COPYFILE_DISABLE=1
set -euo pipefail

platform=$(cd "$(dirname "$0")" && pwd)
hybris=$(realpath "${1:?supply the pinned libhybris Git checkout}")
headers=$(realpath "${2:?supply the pinned Android headers Git checkout}")
output=$(realpath -m "${3:?supply a new build directory}")
[[ $(uname -m) == aarch64 ]]
hybris_revision=ac17d9e228788f7da745609b7a6362d6242bbd71
headers_revision=2c6ac3dcc4f8db593dd69906b0ec22822abfed91
[[ $(git -C "$hybris" rev-parse HEAD) == "$hybris_revision" ]]
[[ $(git -C "$headers" rev-parse HEAD) == "$headers_revision" ]]

mkdir "$output"
mkdir "$output/source" "$output/headers"
git -C "$hybris" archive "$hybris_revision" | tar -x -C "$output/source"
git -C "$headers" archive "$headers_revision" | tar -x -C "$output/headers"
printf 'libhybris=%s\nandroid_headers=%s\n' "$hybris_revision" "$headers_revision" > "$output/SOURCES"
python3 - "$output/source/hybris/common/q/linker.cpp" <<'PY'
from pathlib import Path
import sys

path = Path(sys.argv[1])
text = path.read_text()
start = text.index("// Android's libcrypto is a BoringSSL FIPS build:")
end = text.index("#endif", start)
call = "#if defined(__aarch64__)\n  hybris_neuter_boringssl_integrity_test(this);\n#endif\n"
assert text.count(call) == 1
path.write_text((text[:start] + text[end:]).replace(call, ""))
PY
cd "$output/source/hybris"

NOCONFIGURE=1 ./autogen.sh
./configure --prefix=/usr --libdir=/usr/lib64 --enable-arch=arm64 \
    --enable-adreno-quirks --disable-wayland --disable-wayland_serverside_buffers \
    --with-default-hybris-ld-library-path= \
    --with-android-headers="$output/headers"

make -C common -j4 SUBDIRS=. libhybris-common.la
make -C common/q -j4
for part in properties hardware ui gralloc libsync platforms/common egl; do
    make -C "$part" -j4
done
root="$output/rootfs"
mkdir -p "$root"/{usr/bin,usr/lib64,system,vendor,odm,product,system_ext,linkerconfig,apex,proc,dev/binderfs,dev/__properties__}
mkdir -p "$root/usr/lib64/libhybris/linker"
cp -a common/.libs/libhybris-common.so* properties/.libs/libandroid-properties.so* \
    hardware/.libs/libhardware.so* ui/.libs/libui.so* gralloc/.libs/libgralloc.so* \
    libsync/.libs/libsync.so* platforms/common/.libs/libhybris-platformcommon.so* \
    egl/.libs/libEGL.so* egl/platforms/common/.libs/libhybris-eglplatformcommon.so* \
    "$root/usr/lib64/"
install -m 0755 common/q/.libs/q.so "$root/usr/lib64/libhybris/linker/"
install -m 0755 egl/platforms/null/.libs/eglplatform_null.so "$root/usr/lib64/libhybris/"

cc -O2 -Wall -Wextra -Werror "$platform/egl-init-probe.c" -L"$root/usr/lib64" \
    -Wl,-rpath-link,"$root/usr/lib64" -l:libEGL.so.1 -o "$root/usr/bin/egl-init-probe"
cc -O2 -Wall -Wextra -Werror -static -s "$platform/egl-probe-mount.c" -o "$output/egl-probe-mount"
export LD_LIBRARY_PATH="$root/usr/lib64"
for path in "$root/usr/bin/egl-init-probe" "$root/usr/lib64/libhybris/eglplatform_null.so" \
            "$root/usr/lib64/libhybris/linker/q.so"; do
    test -f "$path"
    ldd "$path" |
        awk '/=> not found/ { print > "/dev/stderr"; missing=1 } $2 == "=>" && $3 ~ /^\// { print $3 } END { exit missing }'
done | LC_ALL=C sort -u > "$output/host-libs"
while IFS= read -r path; do
    if [[ "$path" != "$root/"* ]]; then
        install -m 0755 "$path" "$root/usr/lib64/"
    fi
done < "$output/host-libs"
loader=$(readelf -l "$root/usr/bin/egl-init-probe" |
    sed -n 's/.*Requesting program interpreter: \(.*\)].*/\1/p')
[[ "$loader" == /lib/ld-linux-aarch64.so.1 ]]
install -D -m 0755 "$loader" "$root$loader"
tar --exclude='._*' --exclude='.DS_Store' --owner=0 --group=0 -czf "$output/marble-egl.tgz" -C "$root" .
cd "$output"
sha256sum marble-egl.tgz egl-probe-mount | tee SHA256SUMS
