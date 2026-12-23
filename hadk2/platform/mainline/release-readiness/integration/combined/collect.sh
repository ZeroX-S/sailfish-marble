#!/bin/bash
export COPYFILE_DISABLE=1
# Run from the repository root with an existing integration/revision3 trial.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
w=$PWD/work/marble-mainline
q=$here/../../kernel/transport
k=$(cat "$w/kernel-abi-20261218/builder")
[[ "$k" =~ ^/var/tmp/marble-kabi[.][a-zA-Z0-9]+$ ]]
vm=$k/integration/revision3
dest=$w/combined-20261219
grep -Fxq 'revision3=pass|kernel=1|adaptation=41|graphics=6|total=48|installed=796|overlay=1|physical=0' "$dest/start.log"
[ ! -e "$dest/reports" ]
limactl shell marble-hadk -- bash -c "cd $vm; tar -cf - reports lab*.log final.sha256 guest.sh run-guest.sh manifest.py reconcile.py" |tar -C "$dest" -xf -
COPYFILE_DISABLE=1 tar --exclude='._*' --exclude='.DS_Store' --no-xattrs -cf - -C "$here" extra.sh export.sh -C "$q" boot-assert.sh psi-assert.sh export-guest.sh |
limactl shell marble-hadk -- bash -c "set -e;cd $vm;mkdir template;tar -C template -xf -; bash template/export.sh" > "$dest/export.log" 2>&1
tail -9 "$dest/export.log"
[ ! -e "$dest/lab10-qemu.ext4" ]
limactl shell marble-hadk -- bash -c "cd $vm; tar -czSf - lab10-qemu.ext4" |tar -C "$dest" -xzf -
(cd "$dest"; tail -1 export.log|shasum -a256 -c -)
