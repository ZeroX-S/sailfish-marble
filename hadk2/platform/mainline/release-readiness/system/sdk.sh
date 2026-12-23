#!/bin/bash
# Execute from the SFOS SDK builder. Caller supplies paths visible to the VM.
set -euo pipefail
if [ -z "${IN_SDK:-}" ];then
 exec /opt/sailfish-hadk/platform/sdks/sfossdk/sdk-chroot -u builder -m all /usr/bin/env IN_SDK=1 /bin/bash "/parentroot$0" "/parentroot$1" "/parentroot$2"
fi
lock=/home/builder/.sailfish-sdk-build.lock
mkdir "$lock"
d=$(mktemp -d /home/builder/marble-power.XXXXXXXX)
trap 'rmdir "$lock"; rm -rf "$d"' EXIT
src=$(cd "$(dirname "$0")/.." && pwd)
cp -R "$src"/{mce,thermal,system} "$d/"
for f in mce-1.122.7 dsme-0.84.9 libdsme-0.67.0;do mkdir "$d/$f";done
cp "$1/mce-1.122.7/"{mce,datapipe,musl-compatibility}.h "$d/mce-1.122.7/"
cp -R "$1/dsme-0.84.9/include" "$d/dsme-0.84.9/"
cp "$1/dsme-0.84.9/modules/"{dbusproxy,thermalmanager}.h "$d/dsme-0.84.9/"
cp -R "$1/libdsme-0.67.0/include" "$d/libdsme-0.67.0/"
cd "$d"
export SOURCE_DATE_EPOCH=1797552000
sb2 -t SailfishOS-5.1.0.11-aarch64 /bin/bash -ec '
set -eu
cflags="-O2 -g0 -Wall -Wextra -Werror -fPIC -D_FORTIFY_SOURCE=2 -fstack-protector-strong -Wl,-z,relro,-z,now -Wl,--as-needed -Imce-1.122.7"
glib=$(pkg-config --cflags --libs glib-2.0)
gcc $cflags -shared mce/marble-mempsi.c -o marble-mempsi.so $glib
gcc $cflags -shared -Idsme-0.84.9 -Idsme-0.84.9/include -Ilibdsme-0.67.0/include thermal/marble-thermal.c -o marble-thermal.so
gcc $cflags -pie system/check-sources.c -o check-sources $glib
gcc $cflags -pie mce/test-memory.c -o test-memory $glib
for f in marble-mempsi.so marble-thermal.so check-sources test-memory;do
 file "$f";readelf -d "$f"|grep NEEDED
done'
cp marble-mempsi.so marble-thermal.so check-sources test-memory "$2/"
