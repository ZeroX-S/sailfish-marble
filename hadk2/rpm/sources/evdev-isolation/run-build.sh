#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
remote=$(limactl shell marble-hadk -- mktemp -d /tmp/wave18b.XXXXXXXX)
cleanup() {
    status=$?
    limactl shell marble-hadk -- python3 -c 'import shutil,sys; shutil.rmtree(sys.argv[1])' "$remote" || status=1
    limactl stop marble-hadk || status=1
    limactl list
    exit "$status"
}
trap cleanup EXIT
COPYFILE_DISABLE=1 tar --no-xattrs -cf - baseline qt-inputs source | limactl shell marble-hadk -- tar -xf - -C "$remote"
build_status=0
limactl shell marble-hadk -- bash -c 'cd "$1" && bash source/vm-build.sh' bash "$remote" || build_status=$?
if [ "$build_status" -ne 0 ]; then
    limactl shell marble-hadk -- tar -cf - -C "$remote" inspection | tar -xf - || :
    exit "$build_status"
fi
limactl shell marble-hadk -- tar -cf - -C "$remote" inspection libmarblecoveralpha.so | tar -xf -
