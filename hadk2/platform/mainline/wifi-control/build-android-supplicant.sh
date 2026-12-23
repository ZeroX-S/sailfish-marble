#!/bin/bash
# Build from pinned prepared sources and the owned Android API32 ABI inputs.
set -euo pipefail
export LC_ALL=C
if [[ $# != 4 || $(uname -s):$(uname -m) != Linux:aarch64 ]]; then
    printf 'Usage (aarch64 Linux): %s PREPARED_INPUTS NDK_SYSROOT CLANG_RESOURCE NEW_OUTPUT\n' "$0" >&2
    exit 2
fi
source=$(cd -- "$(dirname -- "$0")" && pwd -P)
input=$(realpath -- "$1")
wifi_sysroot=$(realpath -- "$2")
wifi_resource=$(realpath -- "$3")
parent=$(realpath -- "$(dirname -- "$4")")
output=$parent/$(basename -- "$4")
[[ ! -e $output && ! -L $output ]]
# These paths are substituted into compiler argument lists in a GNU makefile.
for path in "$input" "$wifi_sysroot" "$wifi_resource" "$output"; do
    [[ $path =~ ^/[a-zA-Z0-9_./+-]+$ ]] || { printf 'Build paths must not contain whitespace/metacharacters\n' >&2; exit 1; }
done
for command in git python3 meson ninja hidl-gen clang-19 clang++-19 llvm-ar-19 llvm-strip-19; do
    command -v "$command" >/dev/null
done
python3 - "$input" "$source/android12-source-lock.json" <<'PY'
import hashlib,json,subprocess,sys
from pathlib import Path
root=Path(sys.argv[1]); lock=json.loads(Path(sys.argv[2]).read_text())
for name,item in lock['git'].items():
    actual=subprocess.check_output(['git','-C',str(root/name),'rev-parse','HEAD'],text=True).strip()
    if actual != item['commit']: raise SystemExit('source commit mismatch: '+name)
for name,item in lock['archives'].items():
    if hashlib.sha256((root/name).read_bytes()).hexdigest() != item['sha256']:
        raise SystemExit('source archive mismatch: '+name)
PY
mkdir "$output"
while IFS=$'\t' read -r name commit; do
    mkdir "$output/$name"
    git -C "$input/$name" archive "$commit" | tar -xf - -C "$output/$name"
done < <(python3 - "$source/android12-source-lock.json" <<'PY'
import json,sys
for name,item in json.load(open(sys.argv[1]))['git'].items(): print(name+'\t'+item['commit'])
PY
)
mkdir -p "$output"/{interfaces/wifi,bionic-include,security,generated,vndk-libs,empty-pc}
tar -xJf "$input/dbus-1.16.2.tar.xz" -C "$output"
tar -xzf "$input/bionic-libc-include.tar.gz" -C "$output/bionic-include"
tar -xzf "$input/interfaces-wifi.tar.gz" -C "$output/interfaces/wifi"
tar -xzf "$input/keystore-include.tar.gz" -C "$output/security"
ln -s "$input/vndk-include" "$output/vndk-include"
abi=(libbase libhidlbase libutils libcutils libc++ libnl libssl libcrypto liblog
     libkeystore-engine-wifi-hidl libkeystore-wifi-hidl)
for version in 1.0 1.1 1.2 1.3 1.4; do abi+=("android.hardware.wifi.supplicant@$version"); done
for library in "${abi[@]}"; do
    file "$input/vndk-libs/$library.so" | grep -Fq 'ARM aarch64'
    cp -L -- "$input/vndk-libs/$library.so" "$output/vndk-libs/"
done
ln -s libnl.so "$output/vndk-libs/libnl-genl.so"
ln -s libnl.so "$output/vndk-libs/libnl-route.so"
(
    cd "$output"
    for version in 1.0 1.1 1.2 1.3 1.4; do
        hidl-gen -Lc++-headers -o generated -randroid.hardware:interfaces \
            -randroid.hidl:libhidl/transport "android.hardware.wifi.supplicant@$version"
    done
    hidl-gen -Lc++-headers -o generated -randroid.hardware:interfaces \
        -randroid.hidl:libhidl/transport android.hardware.wifi@1.0
)
python3 - "$output" "$source" "$wifi_sysroot" "$wifi_resource" <<'PY'
from pathlib import Path
import sys
root,source,sysroot,resource=map(Path,sys.argv[1:])
# hidl-gen 10 emits non-inline enum specializations; make them valid C++17
# definitions without changing the HIDL wire types or interface hashes.
for path in (root/'generated').rglob('*.h'):
    data=path.read_text().replace('template<> constexpr std::array','template<> inline constexpr std::array')
    path.write_text(data)
for template,target in [('Makefile.dual.in','wpa/wpa_supplicant/Makefile.dual'),('android32.ini.in','android32.ini')]:
    data=(source/template).read_text().replace('@ROOT@',str(root)).replace('@SYSROOT@',str(sysroot)).replace('@RESOURCE@',str(resource))
    (root/target).write_text(data)
(root/'wpa/wpa_supplicant/.config').write_bytes((source/'supplicant-android12.config').read_bytes())
PY
patch -d "$output/wpa" -p1 < "$source/wpa-android12-dbus-mask-null.patch"
PKG_CONFIG_PATH= meson setup "$output/dbus-build" "$output/dbus-1.16.2" \
    --cross-file "$output/android32.ini" --prefix=/usr --libdir=lib --buildtype=release \
    --default-library=static --auto-features=disabled -Dmessage_bus=false -Dtools=false \
    -Dmodular_tests=disabled -Duser_session=false -Dtraditional_activation=false \
    -Druntime_dir=/run -Dsystem_socket=/run/dbus/system_bus_socket
ninja -C "$output/dbus-build"
DESTDIR="$output/dbus-install" meson install -C "$output/dbus-build"
(
    cd "$output/wpa/wpa_supplicant"
    PKG_CONFIG_PATH= PKG_CONFIG_LIBDIR="$output/dbus-install/usr/lib/pkgconfig" \
      PKG_CONFIG_SYSROOT_DIR="$output/dbus-install" make -f Makefile.dual -j4 wpa_supplicant
)
install -m 0755 "$output/wpa/wpa_supplicant/wpa_supplicant" "$output/wpa_supplicant"
cp "$output/wpa/COPYING" "$output/COPYING.wpa"
cp "$output/dbus-1.16.2/COPYING" "$output/COPYING.dbus"
cp "$source/android12-source-lock.json" "$output/SOURCE.json"
(
    cd "$output"
    sha256sum vndk-libs/*.so wpa/wpa_supplicant/Makefile.dual \
      wpa/wpa_supplicant/.config > BUILD-INPUTS.sha256
    sha256sum wpa_supplicant COPYING.wpa COPYING.dbus BUILD-INPUTS.sha256 SOURCE.json > SHA256SUMS
)
printf 'marble_android_supplicant_build=ready|api=32|interfaces=hidl1.4,dbus|output=%s\n' "$output"
