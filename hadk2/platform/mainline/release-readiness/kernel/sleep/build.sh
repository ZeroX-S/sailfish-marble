#!/bin/bash
set -euo pipefail
s=/var/lib/marble-hadk/build-qtwayland-premul/build.de5HJn/sysroot
export LC_ALL=C SOURCE_DATE_EPOCH=1797552000
echo '08b9799486aea40643bf2673c2b33eadf92e07130640b3bf0eecb8011c43f111  libiphb.h' |sha256sum -c -
sudo -n cat ../integration/revision2/lab8/usr/lib64/libiphb.so.0.0.0 > libiphb.so.0
echo 'c746d94d90b0b307e354dbad410f1e6330ab2809f0f45dd416a0145d6547e48c  libiphb.so.0' |sha256sum -c -
for n in 1 2;do
 "$s/usr/bin/gcc" --sysroot="$s" -B"$s/usr/lib64/" -B/usr/bin/ -O2 -Wall -Wextra -Werror -D_FORTIFY_SOURCE=2 -fPIE -fstack-protector-strong -pie listener.c -L. -L"$s/usr/lib64" -L"$s/lib64" -Wl,-rpath-link,"$s/usr/lib64" -Wl,-rpath-link,"$s/lib64" -Wl,-z,now,-z,relro -l:libiphb.so.0 -o "listener$n"
done
cmp listener1 listener2
readelf -h listener1|grep AArch64
readelf -d listener1|grep NEEDED
sha256sum listener1
