"""Audit name coverage before final linking, excluding all unbuilt assumptions."""
import json,hashlib,collections,sys
from pathlib import Path
n,old=map(Path,sys.argv[1:])
b=n/'base-only'
norm=lambda path:Path(path).stem.replace('-','_')
plan=[norm(x) for x in (b/'modules.order').read_text().splitlines()]
builtins={norm(x) for x in (b/'modules.builtin').read_text().splitlines()}
assert len(set(plan))==len(plan)
actual={r['module'] for r in json.loads((old/'module-summary.json').read_text())['modules']}
old_names={norm(x.split('  ./')[1]) for x in (old/'modules.log').read_text().splitlines() if '  ./' in x}
external={norm(l.split('  ')[1]) for l in (n/'objects.sha256').read_text().splitlines() if '  external/' in l}
expected=set(plan)|builtins|external
uncovered=actual-expected
assert not uncovered,uncovered
early={norm(k) for k in json.loads((n/'early.json').read_text())['early_modules']}
assert len(early)==19 and early<=set(plan), early-set(plan)
mod_paths={Path(l.split('|')[1]) for l in (n/'current-boundaries.log').read_text().splitlines() if l.startswith('payload|')}
assert len(mod_paths)==96 and all(norm(p.name) in set(plan)|external for p in mod_paths)
assert not set(plan)&external
records=[r.split() for r in (b/'Module.symvers').read_text().splitlines()]
assert any(r[1]=='module_layout' for r in records) and all(int(r[0],16) for r in records)
print(json.dumps(dict(candidate=(b/'include/config/kernel.release').read_text().strip(),stage='pre-link-inventory-only',tree_modules=len(plan),builtins=len(builtins),
    planned_external=sorted(external),expected_total=len(set(plan)|external),old_only=sorted(old_names-expected),live_past_names=len(actual),
    builtins_from_live=sorted(actual&builtins),new_tree_from_live=len(actual&set(plan)),external_from_live=sorted(actual&external),uncovered=sorted(uncovered),
    ramdisk_planned=len(early),symbol_crcs=len(records),payload_paths_planned=len(mod_paths),device_qualified=False),indent=2))
