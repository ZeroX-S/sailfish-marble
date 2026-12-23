#!/bin/bash
# Build only the platformcommon target. No device library edits.
set -euo pipefail
export LC_ALL=C
s=/var/lib/marble-hadk/build-qtwayland-premul/build.de5HJn/sysroot
root=/var/lib/marble-hadk/halium-api32/release-5.3.0.26/parity-r1/root
dep=/var/lib/marble-hadk/build-camera-viewfinder/root
rev=02f9f62678ba2902d5fc0a180e0526525cca0a3b
d=$PWD
echo 'b3c890653a3aac772fa6c56d1728622d16565e03b283347176905da71520b3fc  upstream.tgz'|sha256sum -c -
if [ ! -e release.lib ];then
 mkdir -p release.lib
 for f in libhybris-platformcommon.so.1 libhybris-common.so.1 libgralloc.so.1 libhardware.so.2 libui.so.1 libsync.so.2;do
  sudo -n cat "$root/usr/lib64/$f" > "release.lib/$f"
 done
fi
echo '58d708d64ba38c990c8ca9b9e27fde917be9fe5be66a434563e2a47b6109e1bb  release.lib/libhybris-platformcommon.so.1'|sha256sum -c -
echo '139002dc9676e7bac183740f9db04b8c92996b6dec0ab84a2d1eeb6ab063a01b  release.lib/libgralloc.so.1'|sha256sum -c -
if [ ! -e android ];then
 mkdir android
 sudo -n -u marblebuild tar --dereference -C /var/lib/marble-hadk/android-source -cf - \
  frameworks/native/libs/{nativewindow,nativebase,arect}/include \
  system/core/lib{system,cutils,sync}/include hardware/libhardware/include/hardware |tar -C android -xf -
fi
(cd android;sha256sum --quiet -c ../headers.sha256)
sha256sum -c - <<'LIBS'
15a97d319c0d01fb95b57c127aeeb735c77f1a8111a3af5a503d26576e8349d9  release.lib/libhardware.so.2
8af4adb55ac16f733b34224475426e7dbe51cf3031516a1e85d45dd60a13fb61  release.lib/libhybris-common.so.1
f9855cbefcd3776723f8b75073d5d585c466e0c1bc0c305a1d2e1265d973b119  release.lib/libsync.so.2
f9eb1087a31d69f02ea86b9df600660c0f1ea68db62c607f480e47638ab45eed  release.lib/libui.so.1
LIBS
w=$(mktemp -d);trap 'rm -rf "$w"' EXIT
tar -xf upstream.tgz -C "$w" --no-same-owner
cd "$w/libhybris-$rev"
patch --fuzz=0 -p1 < "$d/0001-platformcommon-link-gralloc.patch"
grep -Fq 'libhybris_platformcommon_la_LIBADD = $(top_builddir)/gralloc/libgralloc.la' hybris/platforms/common/Makefile.am
c=$PWD/hybris
cd hybris/platforms/common
wayland-scanner public-code <wayland-android.xml > wayland-android-protocol.c
wayland-scanner server-header <wayland-android.xml > wayland-android-server-protocol.h
wayland-scanner client-header <wayland-android.xml > wayland-android-client-protocol.h
cat > config.h <<'HDR'
#define WANT_WAYLAND 1
#define HAVE_WAYLAND 1
HDR
cat > android-config.h <<'HDR'
#pragma once
#define ANDROID_VERSION_MAJOR 12
#define ANDROID_VERSION_MINOR 1
#define ANDROID_VERSION_PATCH 0
#define ANDROID_VERSION_API 32
#define __ANDROID_API__ 32
#define __INTRODUCED_IN(a)
#define __INTRODUCED_IN_64(a)
#define _Nullable
#define _Nonnull
HDR
opt=(--sysroot="$s" -O2 -fPIC -Wall -Wformat -Werror=format-security -fstack-protector-strong -D_FORTIFY_SOURCE=2 -I. -I"$c/include" -I"$c/egl" -I"$c/common")
for x in frameworks/native/libs/{nativewindow,nativebase,arect} system/core/lib{system,cutils,sync} hardware/libhardware; do opt+=(-I"$d/android/$x/include"); done
opt+=(-idirafter "$dep/usr/include" -idirafter /usr/include/aarch64-linux-gnu -idirafter /usr/include)
gcc "${opt[@]}" -c wayland-android-protocol.c
for file in nativewindowbase platformcommon windowbuffer server_wlegl server_wlegl_handle server_wlegl_buffer; do
 g++ "${opt[@]}" -std=gnu++17 -c "$file.cpp"
done
link=(-shared -Wl,-soname,libhybris-platformcommon.so.1 -Wl,-z,now,-z,relro -Wl,--as-needed -L"$d/release.lib" -L"$s/usr/lib64" -Wl,-rpath-link,"$d/release.lib" -Wl,-rpath-link,"$s/usr/lib64" -Wl,-rpath-link,"$s/lib64" -l:libhybris-common.so.1 -l:libsync.so.2 -lwayland-client -lwayland-server -Wl,--no-as-needed -l:libm.so.6 -Wl,--as-needed)
g++ --sysroot="$s" ./*.o "${link[@]}" -o "$d/baseline.so"
g++ --sysroot="$s" ./*.o "${link[@]}" -Wl,-z,defs -l:libgralloc.so.1 -o "$d/fixed.so"
g++ "${opt[@]}" -std=gnu++17 "$d/window.cpp" -Wl,-z,now -Wl,-rpath-link,"$d/release.lib" -Wl,-rpath-link,"$s/usr/lib64" -Wl,-rpath-link,"$s/lib64" -Wl,--allow-shlib-undefined "$d/fixed.so" -o "$d/window"
cd "$d"
gcc -std=c11 -O2 -Wall -Werror -Wextra -fPIE -pie -Wl,-z,now verify.c -ldl -o verify
for file in release.lib/libhybris-platformcommon.so.1 baseline.so fixed.so;do
 nm -D --defined-only "$file" --format=posix|awk '{print $1,$2}'|sort >"${file##*/}.exports"
 sha256sum "$file"
 readelf -d "$file"|grep -E 'NEEDED|SONAME'|cut -c49-
done
diff -u baseline.so.exports fixed.so.exports
diff -u libhybris-platformcommon.so.1.exports fixed.so.exports
nm -D --defined-only --format=posix release.lib/libhybris-platformcommon.so.1|awk '$2!~/[TW]/{print $1,$2,$4}'|sort > original.data
nm -D --defined-only --format=posix fixed.so|awk '$2!~/[TW]/{print $1,$2,$4}'|sort > fixed.data
diff -u original.data fixed.data
for f in baseline.so fixed.so release.lib/libhybris-platformcommon.so.1;do
 readelf -d "$f"|awk -F'[][]' '/NEEDED/{print $2}'|sort > "${f##*/}.needed"
done
cmp baseline.so.needed libhybris-platformcommon.so.1.needed
diff -u <(cat baseline.so.needed <(echo libgralloc.so.1)|sort) fixed.so.needed
readelf -d window|grep NEEDED
if readelf -d window|grep -q 'libgralloc';then exit 1;fi
echo "hybris_build=ready|exports=$(wc -l < fixed.so.exports)"
sha256sum baseline.so fixed.so verify window > SHA256SUMS
