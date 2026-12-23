#!/bin/bash
# Runs on the builder, never on the phone. A guard failure leaves originals
# untouched. The result is a version-specific input directory, never installed.
set -euo pipefail
export LC_ALL=C
[ "$(uname -m)" = aarch64 ]
[[ "$PWD" = /var/tmp/marble-kabi.* ]]
[ ! -e root-candidate ]
grep -Fxq 'board_result=0' follow.log
grep -Fq 'abi_gate=pass|' follow.log
(cd release-tree; sha256sum -c --quiet SHA256SUMS)
python3 rebuild/loaders.py inventory --release release-tree --stage root-candidate >migration.json
python3 - <<'PY'
import json,re,hashlib
from pathlib import Path
report=json.loads(Path('migration.json').read_text())
assert report['staged'] and not report['phone_install']
tree=Path('root-candidate')
mods=Path('release-tree/lib/modules/7.2.8-marble-hadk1')
records=json.loads(Path('rebuild/loader-index.json').read_text())
checked=0
for name in records:
 p=tree/name[1:]
 if not p.name.endswith(('SHA256SUMS','.sha256')):continue
 for line in p.read_text().splitlines():
  if not line.endswith('.ko'):continue
  h,target=line.split()
  if target.startswith('/'):
   candidate=mods/target.split('/7.2.8-marble-hadk1/')[1]
  elif name.endswith('graphics/hwc2-hardware.sha256'):
   candidate=tree/'var/lib/marble-halium/hwc2/assets'/target
  elif name in ('/usr/libexec/marble-native-camera-hal/SHA256SUMS','/usr/libexec/marble-official/camera/hal/SHA256SUMS'):
   # These manifests cover the base camera assets. OV64B40 itself is
   # superseded by the runtime copy; keep the paired module consistent.
   candidate=tree/'usr/share/marble-halium/camera'/target
  else:
   candidate=p.parent/target
  assert candidate.is_file(), (p,candidate)
  assert h==hashlib.sha256(candidate.read_bytes()).hexdigest(),candidate
  checked+=1
assert checked==148
assert len(list(tree.rglob('*.ko')))==98
print('rebased_input_paths=98|verified_manifest_references=%d|note=not-deployable'%checked)
PY
(cd root-candidate;find . -type f -print0 |LC_ALL=C sort -z |xargs -0 sha256sum >../root-candidate.sha256)
echo 'loader_stage=verified|rpm_rebuild=pending|physical_boot=not-run'
