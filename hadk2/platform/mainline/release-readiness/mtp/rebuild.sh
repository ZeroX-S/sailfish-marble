#!/bin/bash
export COPYFILE_DISABLE=1
set -euo pipefail
umask 077
here=$(cd "$(dirname "$0")" && pwd -P)
root=$(cd "$here/../../../../../.." && pwd -P)
d=$root/work/marble-mainline/mtp-20261219
base=$(cat "$root/work/marble-mainline/kernel-abi-20261218/builder")
[[ "$base" =~ ^/var/tmp/marble-kabi\.[a-zA-Z0-9]+$ ]]
cd "$d"
[ "$(git -C upstream rev-parse HEAD)" = 5c97987c19387f153003bb57aa722a891e868d9b ]
[ "$(git -C upstream/dbus-gmain rev-parse HEAD)" = d42176ae4763e5288ef37ea314fe58387faf2005 ]
[ -z "$(git -C upstream status --porcelain)" ]
[ -z "$(git -C upstream/dbus-gmain status --porcelain)" ]
shasum -a256 -c headers.sha256
b=$(limactl shell marble-hadk -- mktemp -d "$base/usb-release-XXXXXXXX")
[[ "$b" = "$base"/usb-release-???????? ]]
echo "builder=$b"
COPYFILE_DISABLE=1 tar --exclude='._*' --exclude='.DS_Store' --no-xattrs --exclude=.git -cf - upstream headers headers.sha256 -C "$here" build.sh package.sh 95-marble-profiles.conf marble-usb.spec modes.patch private.sh test-modes.sh |
 limactl shell marble-hadk -- bash -c "cd $b && tar -xf -"
limactl shell marble-hadk -- bash -s -- "$b" <<'LINUX'
set -euo pipefail
cd "$1"
for n in 2 3;do
 bash build.sh "build-$n"
 bash package.sh "build-$n"
done
cmp build-2/rpm-final/SHA256SUMS build-3/rpm-final/SHA256SUMS
grep -Fq a066b04efc3f77818d49fa13e9aa26aa1b228b419e16594ae4ef0603a17521ca build-2/rpm-final/SHA256SUMS
sudo -n bash private.sh
LINUX
