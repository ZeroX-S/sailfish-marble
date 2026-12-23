#!/bin/bash
export COPYFILE_DISABLE=1
set -euo pipefail
r=/var/lib/marble-hadk/marble-proper-v1/rootfs/marble-gpu/lib
mkdir -p mesa
while read -r h name;do
 [[ "$name" =~ ^lib[A-Za-z0-9_.-]+$ ]]
 sudo -n cat "$r/$name" > "mesa/$name"
 chmod 644 "mesa/$name"
done <mesa.sha256
(cd mesa;sha256sum --quiet -c ../mesa.sha256)
bash build.sh
sha256sum frames mesa/* > SHA256SUMS
tar --exclude='._*' --exclude='.DS_Store' --format=ustar --owner=0 --group=0 --mode=0644 --mtime=@1797552000 -cf gpu.tar SHA256SUMS frames mesa/lib*
sha256sum gpu.tar
