#!/bin/bash
# Private builder only. A fresh staging set keeps the older evidence reproducible.
set -euo pipefail
[[ "$PWD" = /var/tmp/marble-kabi.*/integration && ! -e revision2 ]]
mkdir -m700 revision2
cd revision2
echo 'e73fea4965c7642ebd4d821c9fb713e9c58c7123909bd90c517050b01f624bb3  ../refresh.tar' |sha256sum -c -
tar -xf ../refresh.tar
sha256sum -c --quiet SHA256SUMS
for item in extra extra.sha256 runtime.sha256 installed.tsv known.tsv radio.sh display-posttrans.sh guest.sh manifest.py reconcile.py run-guest.sh private packaging stock pkg01;do
 cp -a "../$item" .
done
mkdir final1 legacy reports
mv board base final1/
(cd final1;sha256sum base/*.rpm board/*.rpm >../final.sha256)
mv old old-headers static.sha256 absent modes overlay legacy/
cp -a ../legacy/{lib,old-modules.sha256} legacy/
(cd legacy;find . -type f -print0 |sort -z |xargs -0 sha256sum >../old.sha;mv ../old.sha SHA256SUMS)
sudo -n cp -a ../seed .
