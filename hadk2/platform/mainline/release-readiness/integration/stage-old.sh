#!/bin/bash
export COPYFILE_DISABLE=1
# Run on macOS with the integration directory prepared in the Linux VM.
set -euo pipefail
d=$(cat "$K/builder")/integration
(cd "$B2";shasum -a256 -c trial.sha256)
(cd "$W/release-official-lvm2-v5";echo '8258fd28da0cbe2eff221e434ae6b32971937c952eaba07bbcd2b46cf76adc9d  modules-7.2.8-uncompressed.tar.zst'|shasum -a256 -c -)
COPYFILE_DISABLE=1 tar --exclude='._*' --exclude='.DS_Store' --no-xattrs -cf - -C "$W/release-official-lvm2-v5" modules-7.2.8-uncompressed.tar.zst -C "$W/hadk-after11-20261218" modules.log -C "$B2" private-trial.tar |limactl shell marble-hadk -- bash -c "cd $d && mkdir -m700 legacy && tar -C legacy -xf -"
limactl shell marble-hadk -- bash -s "$d" <<'LINUX'
set -euo pipefail
cd "$1/legacy"
echo '8258fd28da0cbe2eff221e434ae6b32971937c952eaba07bbcd2b46cf76adc9d  modules-7.2.8-uncompressed.tar.zst'|sha256sum -c -
echo 'c88f388ee13de7c71e7ef35c10f5afd53d0c5ce909b3355a9c3bdcb4336a0270  private-trial.tar'|sha256sum -c -
tar -xf private-trial.tar
sha256sum --quiet -c SHA256SUMS
tar --zstd -xf modules-7.2.8-uncompressed.tar.zst --no-same-owner
grep -E '^[a-f0-9]{64}  [.]\/.*[.]ko$' modules.log > old-modules.sha256
[ "$(wc -l < old-modules.sha256)" -eq 1357 ]
(cd lib/modules/7.2.8;sha256sum -c --quiet ../../../old-modules.sha256)
echo 'legacy_inputs=verified|modules=1357|old_rpms=40'
LINUX
