#!/bin/bash
# This work is confined to a throwaway, private Linux builder directory.
set -euo pipefail
export LC_ALL=C
umask 077
d=$(pwd -P)
[[ "$d" = /var/tmp/marble-kabi.*/integration && "$d" = "$PWD" && ! -e seed ]]
base=/var/lib/marble-hadk/halium-api32/release-5.3.0.26/parity-r1
sudo -n cmp "$base/installed.tsv" known.tsv
[ "$(wc -l <known.tsv)" -eq 723 ]
if findmnt -rn -o TARGET|grep -Fq "$base/root";then exit 32;fi
sudo -n grep -Fxq VERSION_ID=5.3.0.26 "$base/root/etc/sailfish-release"
sha256sum -c --quiet extra.sha256
(cd p1;sha256sum -c --quiet ../rpms.sha256)
(cd packaging;sha256sum -c --quiet SHA256SUMS)
sha256sum -c --quiet runtime.sha256
sudo -n mkdir -m700 seed
sudo -n tar --one-file-system --exclude='./home/*' --exclude='./root/*' \
 --exclude='./etc/ssh/ssh_host_*' --exclude='./run/*' --exclude='./tmp/*' \
 --exclude='./dev/*' --exclude='./proc/*' --exclude='./sys/*' --exclude='./var/log/*' \
 -C "$base/root" -cf - . |sudo -n tar -C seed -xf -
sudo -n chmod 700 seed
echo "builder_seed=offline|rpm_headers=723|private_user_dirs=excluded"
