#!/usr/bin/env bash
set -euo pipefail

platform=$(cd "$(dirname "$0")" && pwd)
sdk=$(realpath "${1:?Sailfish 5.3.0.22 build root required}")
rpms=$(realpath "${2:?verified Sailfish NFC RPM directory required}")
sources=$(realpath "${3:?directory containing nfcd, libncicore and nfcd-pn54x-plugin required}")
modules=$(realpath "${4:?matched kernel module directory required}")
symvers=$(realpath "${5:?matched kernel symbol table required}")
output=$(realpath -m "${6:?new NFC bundle output directory required}")
inputs="$platform/nfc-sailfish-5.3.0.22.SHA256SUMS"

[[ $(uname -m) == aarch64 ]]
(cd "$rpms" && sha256sum -c "$inputs")
mkdir "$output"
mkdir "$output/root" "$output/modules"
python3 "$platform/../../kernel/stage-native-modules.py" "$modules" "$output/modules" \
    i2c-msm-geni.ko nfc_i2c.ko > "$output/modules.load"
python3 "$platform/../../kernel/check-kernel-module-crcs.py" "$symvers" "$output/modules" --require-all
printf '%s\n' "${modules##*/}" > "$output/kernel.release"

build=$(mktemp -d)
trap 'rm -rf "$build"' EXIT
prefix="$build/prefix"
mkdir "$prefix"
while read -r _ name; do
    chroot "$sdk" /usr/bin/rpm2cpio - < "$rpms/$name" | (cd "$prefix" && cpio -idm --quiet)
    case "$name" in
        *-devel-*) ;;
        *) chroot "$sdk" /usr/bin/rpm2cpio - < "$rpms/$name" | (cd "$output/root" && cpio -idm --quiet) ;;
    esac
done < "$inputs"
cp -a "$sdk/usr/lib64/"{libglibutil,libdbusaccess}.so.* "$prefix/usr/lib64/"
pc="$prefix/usr/lib64/pkgconfig"
sed -i -E "s@^includedir=/usr/include@includedir=$prefix/usr/include@;s@^libdir=/usr/lib64@libdir=$prefix/usr/lib64@;s@^prefix=/usr\$@prefix=$prefix/usr@" "$pc/"*.pc
export PKG_CONFIG_PATH="$pc"

while read -r project revision patch_file; do
    [[ $(git -C "$sources/$project" rev-parse HEAD) == "$revision" ]]
    mkdir "$build/$project"
    git -C "$sources/$project" archive "$revision" | tar -x -C "$build/$project"
    patch --batch --forward -d "$build/$project" -p1 < "$platform/$patch_file"
done <<'SOURCES'
libncicore 66d4f23f70b623f0992b86f9a4928f3c3565f23e libncicore-passive-f.patch
nfcd 6fc7aa906df5b6f2c508aab1832c51827095586e nfcd-local-settings-user.patch
nfcd-pn54x-plugin 2d95c87fdb03776ef638d3dc37cb996c9cbeb82a nfcd-pn54x-marble-transport.patch
SOURCES

make -C "$build/libncicore" -j2 release LIBDIR=usr/lib64
make -C "$build/nfcd/src" -j2 release LIBDIR=usr/lib64 CFLAGS=-DNFC_LOCAL_SETTINGS_UID=100000
make -C "$build/nfcd-pn54x-plugin" -j2 release
install -m 0644 "$build/libncicore/build/release/libncicore.so.1.2.0" "$output/root/usr/lib64/"
install -m 0755 "$build/nfcd/src/build/release/nfcd" "$output/root/usr/sbin/nfcd"
install -Dm 0644 "$build/nfcd-pn54x-plugin/build/release/pn54x.so" "$output/root/usr/lib64/nfcd/plugins/pn54x.so"
install -Dm 0644 "$platform/marble-libncicore.conf" "$output/root/etc/libncicore.conf"
install -d "$output/root/etc/nfcd/plugins"
printf '[Plugin]\nDevice=/dev/nq-nci\n' > "$output/root/etc/nfcd/plugins/pn54x.conf"
cc -O2 -Wall -Wextra -Werror -static -s "$platform/probe-native-nfc.c" -o "$output/probe-native-nfc"
(
    cd "$output"
    sha256sum kernel.release modules.load modules/*.ko probe-native-nfc > modules.SHA256SUMS
    find root -type f -print0 | LC_ALL=C sort -z | xargs -0 sha256sum > SHA256SUMS
    cat modules.SHA256SUMS >> SHA256SUMS
)
