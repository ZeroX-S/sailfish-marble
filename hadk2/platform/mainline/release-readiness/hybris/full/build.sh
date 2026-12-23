#!/bin/bash
# Native ARM64 compiler, using a staged SFOS sysroot. No Ubuntu package
# installation, no library changes to any target.
set -euo pipefail
export MAKEFLAGS=-j1 OMP_NUM_THREADS=1 OMP_THREAD_LIMIT=1 ZSTD_NBTHREADS=1 RPM_BUILD_NCPUS=1
export LC_ALL=C SOURCE_DATE_EPOCH=1774483200 TZ=UTC
top=$PWD
d=$top/${1:?new output directory}
s=/var/lib/marble-hadk/build-qtwayland-premul/build.de5HJn/sysroot
official=/var/lib/marble-hadk/halium-api32/release-5.3.0.26/parity-r1/root
for f in usr/lib64/libwayland-{client.so.0,server.so.0,egl.so.1} usr/lib64/libstdc++.so.6 lib64/libc.so.6;do
 sudo -n cmp "$official/$f" "$s/$f"
 sha256sum "$s/$f"
done
(cd ../dhd;sha256sum --quiet -c "$top/dhd-headers.sha256")
(cd ../source;sha256sum --quiet -c - <<'SUMS'
e1cee1de2cd1ee0d3220ccce8dbb298cff0ba197b802a4d7fa2a45330fb93633  0001-platformcommon-link-gralloc.patch
46f0c4d8c266baae78d04c9cb9d082aeca9ceaf26426048d145c1cbd6604a9b6  libhybris-0.0.5.58.tar.bz2
2cb1fe49e248d0b1d70b6dbc50b9afa8d1c324523245a35c434b8fc60a62f983  libhybris.spec
SUMS
)
mkdir "$d"
tar -xf ../source/libhybris-0.0.5.58.tar.bz2 -C "$d"
cd "$d/libhybris-0.0.5.58/libhybris"
patch -p1 --fuzz=0 < "$top/../source/0001-platformcommon-link-gralloc.patch"
cd hybris
export PATH=$top/prefix/usr/bin:$PATH
export PKG_CONFIG_LIBDIR=$s/usr/lib64/pkgconfig:$s/usr/share/pkgconfig PKG_CONFIG_SYSROOT_DIR=$s
export ACLOCAL_PATH=$top/prefix/usr/share/aclocal
export WAYLAND_SCANNER=/usr/bin/wayland-scanner
autoreconf -vi --force
export CC=$s/usr/bin/gcc CXX=$s/usr/bin/g++
"$CC" --version | head -1
[ "$("$CC" -dumpmachine)" = aarch64-meego-linux-gnu ]
export lt_cv_sys_lib_dlsearch_path_spec="/lib64 /usr/lib64 /lib /usr/lib"
opt="--sysroot=$s -B$s/usr/lib64/ -B/usr/bin/ -O2 -fPIC -Wall -Wformat -Wno-unused-parameter -Werror=format-security -fexceptions -fstack-protector --param=ssp-buffer-size=4 -march=armv8-a -D_FORTIFY_SOURCE=2 -ffile-prefix-map=$d=/usr/src/libhybris"
export CFLAGS="$opt" CXXFLAGS="$opt"
export CPPFLAGS="-I$top/prefix/usr/include -include $top/compat.h"
export LDFLAGS="--sysroot=$s -L$s/usr/lib64 -L$s/lib64 -Wl,-rpath-link,$s/usr/lib64 -Wl,-rpath-link,$s/lib64 -Wl,-z,now,-z,relro"
for part in common properties hardware ui gralloc libsync platforms/common egl glesv1 glesv2 sf input camera vibrator media opencl wifi hwc2 vulkan;do
 LDFLAGS+=" -Wl,-rpath-link,$PWD/$part/.libs"
done
./configure --prefix=/usr --libdir=/usr/lib64 --disable-static --enable-wayland --enable-property-cache --enable-arch=arm64 --with-android-headers="$top/../dhd" --with-default-hybris-ld-library-path=/usr/libexec/droid-hybris/system/lib64:/system/lib64:/odm/lib64:/vendor/lib64 --enable-silent-rules
# Follow the dependency expansion used by the SFOS release. Ubuntu's
# generated libtool skips the libraries brought in via an input .la.
[ "$(grep -c '^link_all_deplibs=no$' libtool)" -eq 2 ]
sed -i 's/^link_all_deplibs=no$/link_all_deplibs=yes/' libtool
make -j1
make -j1 DESTDIR="$d/payload" install
find "$d/payload" -name '*.la' -delete
rm -f "$d/payload"/usr/lib64/{libhybris-vulkanplatformcommon,libvulkan}.so
echo "full_build=complete"
