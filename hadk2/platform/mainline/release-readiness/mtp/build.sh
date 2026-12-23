#!/bin/bash
# On the native ARM64 build VM. Read the reference lab root, never alter it.
set -euo pipefail
export LC_ALL=C SOURCE_DATE_EPOCH=1797552000
[ "$(uname -m)" = aarch64 ]
[ -d "$PWD/../integration/revision2/lab8" ] || sudo -n test -d "$PWD/../integration/revision2/lab8"
base=$(realpath ../integration/revision2)/lab8
ref=$PWD
sha256sum --quiet -c headers.sha256
name=${1:?new work directory}
[[ $name =~ ^[a-z0-9-]+$ && ! -e $name ]]
mkdir -m700 "$name"
cd "$name"
mkdir -p target/usr/lib64 target/lib64 target/lib
for f in "$ref"/headers/*.rpm;do (cd target; rpm2cpio "$f" | cpio --quiet -idmu --no-absolute-filenames);done
for dir in lib lib64 usr/lib64;do
 # Libraries only. No accounts, data, personal keys or service env.
 sudo -n find "$base/$dir" -maxdepth 1 \( -type f -o -type l \) -name '*.so*' -print0 |
 while read -r -d '' path; do printf '%s\0' "${path#"$base/"}";done |
 sudo -n tar -C "$base" --no-recursion --null -T - -cf - | tar -C target -xf -
done
sudo -n cat "$base/usr/sbin/usb_moded" > stock
echo '43eb863f10a2b09431bfe4095326d9c0176d296b2dcf2fea82598d8f1d75380c  stock'|sha256sum -c -
sys=$PWD/target
cp -a "$ref/upstream" baseline
cp -a baseline candidate
patch -d candidate -p1 < "$ref/modes.patch"
flags=( -DSTATIC_CONFIG -D_GNU_SOURCE -DDEBUG -DAPP_SYNC -DMEEGOLOCK -DCONNMAN -DSYSTEMD -DUSE_MER_SSU -DSAILFISH_ACCESS_CONTROL '-DVERSION="0.86.0+mer71"' -I. -Isrc
 -I"$sys/usr/include/dbus-1.0" -I"$sys/usr/lib64/dbus-1.0/include" -I"$sys/usr/include/glib-2.0" -I"$sys/usr/lib64/glib-2.0/include"
 -I"$sys/usr/include" -I"$sys/usr/include/dsme" -I"$sys/usr/include/sailfishaccesscontrol" -I"$sys/usr/include/ssusysinfo"
 --sysroot="$sys" -idirafter /usr/include -idirafter /usr/include/aarch64-linux-gnu -Os -pipe -std=gnu99 -Wall -Wextra -Werror=implicit-function-declaration -fstack-protector-strong -D_FORTIFY_SOURCE=2 -fPIE -pie -Wl,-z,relro,-z,now -Wl,--as-needed
 -Wl,-rpath-link,"$sys/usr/lib64:$sys/lib64:$sys/lib" -L"$sys/usr/lib64" -L"$sys/lib64" -L"$sys/lib" )
libs=( -l:libudev.so.1 -l:libkmod.so.2 -l:libdbus-1.so.3 -l:libssusysinfo.so.1 -l:libdsme.so.0 -l:libsailfishaccesscontrol.so.0 -l:libglib-2.0.so.0 -l:libsystemd.so.0 -pthread )
function needed(){ readelf -d "$1" |awk '/NEEDED/{print $NF}' |sort; }
for tree in baseline candidate;do
 (
 cd "$tree"
 files=( dbus-gmain/dbus-gmain.c )
 for unit in src/*.c;do
  case "$unit" in src/usb_moded-util.c|src/usb_moded-appsync-dbus.c)continue;;esac
  files+=("$unit")
 done
 [ "${#files[@]}" = 24 ]
 gcc "${flags[@]}" -ffile-prefix-map="$PWD"=/usr/src/usb-moded "${files[@]}" "${libs[@]}" -o usb_moded
 strip --strip-unneeded usb_moded
 diff -u <(needed ../stock) <(needed usb_moded)
 ! readelf -d usb_moded|grep -E 'RUNPATH|RPATH'
 readelf -h usb_moded|grep -F AArch64
 readelf -d usb_moded|grep BIND_NOW
 sha256sum usb_moded
 )
done
