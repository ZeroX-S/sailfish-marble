#!/bin/bash
# Build a QEMU-only sample using the two agreed package manifests.
set -euo pipefail
export LC_ALL=C
[[ "$(pwd -P)" =~ ^/var/tmp/marble-kabi[.][A-Za-z0-9]+/integration/revision3$ ]]
[ "$(wc -l < reports/lab10-install/installed.tsv)" = 796 ]
cmp reports/lab10-install/installed.tsv reports/lab9-upgrade/installed.tsv
cmp reports/lab10-install/installed.tsv reports/lab9-install/installed.tsv
sha256sum --strict -c - <<'HASH'
1566e435078435122c1e2ccbf75de29a8075100b4ed969da3d7d040932200d68  template/boot-assert.sh
9174be3240cf708b6d8b1479e3f49c162aa75d3c59a79537b0b077e40f39b1fc  template/psi-assert.sh
50c3deea45020f52a0f346a73ba0d902103f18d770cca410f7cd8099f59c982a  template/export-guest.sh
HASH
sed -e 's|integration/revision2) lab=lab8;ref=lab7|integration/revision3) lab=lab10;ref=lab9|' -e 's/ = lab8 / = lab10 /g' template/export-guest.sh > export-guest.sh
sed -e 's/795/796/g' -e '/^if .*psi-assert/i /bin/sh /marble-lab/extra' template/boot-assert.sh > boot-assert.sh
sed '/^sudo -n install -Dm755 boot-assert.sh/a sudo -n install -Dm755 template/extra.sh "$src/marble-lab/extra"' -i export-guest.sh
cp template/psi-assert.sh .
grep -F 'lab10' export-guest.sh
bash export-guest.sh
