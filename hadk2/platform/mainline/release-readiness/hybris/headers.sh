#!/bin/bash
export COPYFILE_DISABLE=1
set -euo pipefail
[ ! -e dhd ]
mkdir dhd
sudo -n -u marblebuild bash -s <<'SDK' |tar -C dhd -xf -
set -euo pipefail
cd /var/lib/marble-hadk/android-source
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
script=.marble-sailfish-rpms/rpm/dhd/helpers/extract-headers.sh
echo "2868d558e278b5b4f92cdc6ec55131241fba52d49a4a37f76eb57a46bc02c510  $script"|sha256sum --quiet -c -
SKIPGIT=1 sh "$script" -v 12.0.0 -p /usr/include/droid-devel/droid-headers "$PWD" "$tmp/out" >&2
tar --exclude='._*' --exclude='.DS_Store' -C "$tmp/out" -cf - .
SDK
for f in android-version.h android-config.h system/window.h hardware/gralloc.h cutils/native_handle.h sync/sync.h;do test -s "dhd/$f";done
(cd dhd;find . -type f -print0|LC_ALL=C sort -z|xargs -0 sha256sum > ../dhd-headers.sha256)
echo "dhd_headers=$(wc -l <dhd-headers.sha256)"
