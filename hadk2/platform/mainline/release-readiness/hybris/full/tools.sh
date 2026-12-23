#!/bin/bash
# Relocatable build tooling, never install packages in the SDK, VM or phone.
set -euo pipefail
export LC_ALL=C
mkdir -p deps
if ! sha256sum -c --status tools.sha256;then
 (cd deps && apt-get -o Acquire::Retries=1 -o Acquire::http::Timeout=15 download autotools-dev=20220109.1 autoconf=2.71-3 automake=1:1.16.5-1.3ubuntu1 libtool=2.4.7-7build1 libvulkan-dev=1.3.275.0-1build1)
fi
sha256sum -c tools.sha256
[ ! -e prefix ]
mkdir prefix
while read -r _ pkg;do dpkg-deb -x "$pkg" prefix;done <tools.sha256
cd prefix/usr
ln -s aclocal-1.16 bin/aclocal
ln -s automake-1.16 bin/automake
sed -i -E "s@/usr/share/(autoconf|automake-1[.]16|aclocal|libtool)@$PWD/share/\\1@g;s@/usr/bin/(auto(conf|header|m4te|make)|aclocal|libtoolize)@$PWD/bin/\\1@g" bin/{aclocal-1.16,automake-1.16,autoconf,autoheader,autom4te,autoreconf,libtoolize} share/autoconf/autom4te.cfg share/automake-1.16/Automake/Config.pm
cp /usr/share/aclocal/pkg.m4 share/aclocal
export PATH=$PWD/bin:$PATH
for p in autoreconf autoconf automake libtoolize;do "$p" --version|sed -n 1p;done
