#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Internal build step. All downloads and compiler output live in the private workspace.
set -euo pipefail
export LC_ALL=C
cd "${1:?build directory required}"
base=$PWD
[ "$(uname -m)" = aarch64 ]
# shellcheck source=/dev/null
. /etc/os-release
[ "$ID" = ubuntu ] && [ "$VERSION_CODENAME" = noble ]
mkdir -p apt-lists/partial sources deb sysroot out
sed 's/^Types: deb$/Types: deb-src/;s@http://ports@https://ports@' \
    /etc/apt/sources.list.d/ubuntu.sources > ubuntu.sources
sed 's@http://ports@https://ports@' /etc/apt/sources.list.d/ubuntu.sources > ubuntu-deb.sources
options=(-o Dir::Etc::sourcelist="$base/ubuntu.sources" -o Dir::Etc::sourceparts=-
         -o Dir::State::lists="$base/apt-lists" -o APT::Get::List-Cleanup=0
         -o Dir::Cache::pkgcache= -o Dir::Cache::srcpkgcache=)
apt-get "${options[@]}" update
(
    cd sources
    apt-get "${options[@]}" source --download-only \
        'busybox=1:1.36.1-6ubuntu3.1' 'e2fsprogs=1.47.0-2.4~exp1ubuntu4.1' \
        'libarchive=3.7.2-2ubuntu0.9'
    sha256sum -- * > "$base/out/build-sources.txt"
)
(
    cd deb
    apt-get -o Dir::Etc::sourcelist="$base/ubuntu-deb.sources" -o Dir::Etc::sourceparts=- \
        download make bzip2 libacl1-dev libssl-dev
    sha256sum -- * >> "$base/out/build-sources.txt"
)
for package in deb/*.deb; do dpkg-deb -x "$package" sysroot; done
for source in sources/*.orig.tar.*; do
    case "$source" in
        *.asc) continue ;;
        *.bz2) /bin/busybox bunzip2 -c "$source" | tar -xf - ;;
        *) tar -xf "$source" ;;
    esac
done
for name in busybox e2fsprogs libarchive; do
    (
        cd "$name"-*/
        tar -xf "$base"/sources/"${name}"_*.debian.tar.*
        while read -r patch_name options; do
            case "$patch_name" in ''|'#'*) continue ;; esac
            patch -s -p1 --batch < "debian/patches/$patch_name"
        done < debian/patches/series
    )
done
export PATH="$base/sysroot/usr/bin:$PATH" KCONFIG_NOTIMESTAMP=1
(
    cd busybox-1.36.1
    cp debian/config/pkg/static .config
    make -j2 BB_EXTRA_VERSION='Marble Recovery / Ubuntu 1:1.36.1-6ubuntu3.1'
    install -s -m 0755 busybox "$base/out/busybox"
) > busybox-build.log 2>&1 &
bb=$!
(
    cd e2fsprogs-1.47.0
    ./configure --disable-nls --disable-elf-shlibs --disable-uuidd --disable-defrag \
        --disable-fuse2fs --enable-libblkid --enable-libuuid
    make -j2 libs
    make -j2 -C misc mke2fs.static
    make -j2 -C e2fsck e2fsck.static
    install -s -m 0755 misc/mke2fs.static "$base/out/mke2fs"
    install -s -m 0755 e2fsck/e2fsck.static "$base/out/e2fsck"
) > e2fs-build.log 2>&1 &
e2=$!
(
    cd libarchive-3.7.2
    touch aclocal.m4 configure config.h.in Makefile.in
    CPPFLAGS="-I$base/sysroot/usr/include" \
        LDFLAGS="-L$base/sysroot/usr/lib/aarch64-linux-gnu -static" \
        ./configure --disable-shared --enable-static --disable-dependency-tracking \
        --enable-bsdtar --disable-bsdcpio --disable-bsdcat --disable-bsdunzip \
        --without-xml2 --without-expat --without-openssl --without-nettle \
        --without-bz2lib --without-lz4 --without-lzma --without-lzo2 --without-iconv \
        --without-libb2 --with-zlib --with-zstd --with-acl
    make -j2 bsdtar bsdtar_LDFLAGS=-all-static
    for feature in LIBACL LIBZ LIBZSTD SYS_XATTR_H; do grep -qx "#define HAVE_$feature 1" config.h; done
    install -s -m 0755 bsdtar "$base/out/tar"
) > archive-build.log 2>&1 &
arc=$!
status=0
wait "$bb" || { tail -60 busybox-build.log >&2; status=1; }
wait "$e2" || { tail -60 e2fs-build.log >&2; status=1; }
wait "$arc" || { tail -60 archive-build.log >&2; status=1; }
(( status == 0 ))
bash "$base/link-tools.sh" "$base" "$base" || { tail -60 "$base/link.log" >&2; exit 1; }
