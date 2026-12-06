#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
set -euo pipefail
umask 022
here=$(cd -- "$(dirname -- "$0")" && pwd)
repo=$(cd -- "$here/../.." && pwd)
out=${1:-"$repo/work/builds/recovery-zip-engine-v1/tools-arm64"}

if [[ $out != /* ]]; then out=$PWD/$out; fi
if (( $# > 1 )); then echo 'usage: build-static-tools.sh [output-directory]' >&2; exit 2; fi
vm=marble-hadk
base=/var/lib/marble-hadk/build-p8-recovery-engine
uid=$(limactl shell "$vm" -- id -u)
gid=$(limactl shell "$vm" -- id -g)
limactl shell "$vm" -- sudo -n install -d -o "$uid" -g "$gid" -m 0755 "$base"
stage=$(limactl shell "$vm" -- mktemp -d "$base/.static.XXXXXXXX")
cleanup() { limactl shell "$vm" -- rm -rf -- "$stage"; }
trap cleanup EXIT
COPYFILE_DISABLE=1 tar --format=ustar -C "$here/recovery" -cf - update-binary update-binary.c link-tools.sh build-in-lima.sh |
    limactl shell "$vm" -- tar -C "$stage" -xf -
limactl shell "$vm" -- bash "$stage/build-in-lima.sh" "$stage"
mkdir -p "$out"
limactl shell "$vm" -- tar -C "$stage/out" -cf - busybox mke2fs e2fsck tar update-binary SHA256SUMS static-elf.txt build-sources.txt |
    tar -C "$out" -xf -
