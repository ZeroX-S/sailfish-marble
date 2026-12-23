#!/bin/bash
# ARM64-only, build both libraries from identical headers in the lab.
set -euo pipefail
export LC_ALL=C SOURCE_DATE_EPOCH=1797552000
[[ "$PWD" = /var/tmp/marble-kabi.*/sleep-virt ]]
sys=$(realpath ../usb-release/build-2/target)
echo "053232e0e052e9465d66707e9ebd4d78aef2a0934d1975a9c59c81f9cdd8c332  iphb.tar.gz" |sha256sum --strict -c -
echo 'd550cfcb94119d6191ae96e441cdf9ecad7bacffaf1052c55cb432e0aa691235  mce-headers.rpm
67b015814af6c288edbb33c146d29982197a1584973fe11d7ed5ebbddc9d9768  dsme.tar.gz' |sha256sum --strict -c -
mkdir -p mce-src iphb-src/iphbd
(cd mce-src; rpm2cpio ../mce-headers.rpm|cpio -idmu --quiet --no-absolute-filenames)
mkdir -p src
tar --strip-components=1 -xf dsme.tar.gz -C src
tar --strip-components=2 -xf iphb.tar.gz -C iphb-src/iphbd 'libiphb-1.2.8/src/iphb_internal.h' 'libiphb-1.2.8/src/libiphb.h'
sudo -n cat ../integration/revision2/lab8/usr/lib64/dsme/iphb.so > official.so
echo 'e45874106dfdadc84285e39eaa3b7b695e44c18941f8f89cbffa73bed1554748  official.so' |sha256sum --strict -c -
defs=( --sysroot="$sys" -idirafter /usr/include -idirafter /usr/include/aarch64-linux-gnu -O2 -g0 -std=gnu11 -D_GNU_SOURCE -D_FILE_OFFSET_BITS=64 -fPIC -fstack-protector-strong -D_FORTIFY_SOURCE=2 -Wl,-z,relro,-z,now
 -I"$sys/usr/include/dbus-1.0" -I"$sys/usr/lib64/dbus-1.0/include" -I"$sys/usr/include/glib-2.0" -I"$sys/usr/lib64/glib-2.0/include"
 -I"$sys/usr/include" -Isrc -Isrc/modules -Imce-src/usr/include -Iiphb-src -Wall -Wextra -Werror=implicit-function-declaration
 -L"$sys/usr/lib64" -L"$sys/lib64" -L"$sys/lib" -Wl,-rpath-link,"$sys/usr/lib64:$sys/lib64:$sys/lib" )
readelf -d official.so |grep -E 'NEEDED|SONAME' || :
for tag in reference protected earlier;do
 if [ "$tag" = earlier ];then patch -d src -p1 < whole-seconds.patch;fi
 if [ "$tag" = protected ];then patch -d src -p1 < wakeup.patch;fi
 gcc "${defs[@]}" -pthread -shared -Wl,-soname,iphb.so src/modules/iphb.c -Wl,--as-needed -l:libglib-2.0.so.0 -l:libdbus-1.so.3 -o "$tag.so"
 strip --strip-unneeded "$tag.so"
 sha256sum "$tag.so"
done
for f in reference.so protected.so earlier.so;do
 diff -u <(readelf -d official.so |awk '/NEEDED/{print $NF}'|sort) <(readelf -d "$f" |awk '/NEEDED/{print $NF}'|sort)
 diff -u <(nm -D --defined-only official.so|awk '{print $2,$3}'|sort) <(nm -D --defined-only "$f"|awk '{print $2,$3}'|sort)
done
