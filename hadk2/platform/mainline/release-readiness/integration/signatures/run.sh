#!/bin/bash
export COPYFILE_DISABLE=1
# Offline detached-signature check in the existing Linux builder. No SSH to the handset.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd -P)
repo=$(cd "$here/../../../../../../.." && pwd -P)
cd "$repo/work/marble-mainline/signatures-20261219"
COPYFILE_DISABLE=1 tar --exclude='._*' --exclude='.DS_Store' --no-xattrs -cf - device.log known.asc jolla.xml adaptation.xml jolla.asc adaptation.asc jolla.key adaptation.key apps.{xml,asc,key} hotfixes.{xml,asc,key} -C "$here" recheck.sh |
 limactl shell marble-hadk -- bash -c '
  set -euo pipefail
  work=$(mktemp -d /var/tmp/marble-index.XXXXXXXX)
  cd "$work"
  trap "cd /;rm -rf -- \"$work\"" EXIT
  tar -xf -
  bash recheck.sh "$1"
 ' bash "${1:-minimal}"
