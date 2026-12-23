"""Partition a pinned, complete package set into real dependency transactions."""
import sys,hashlib,json
from pathlib import Path
here=Path(__file__).resolve().parent
d=Path(sys.argv[1]).resolve()
w=d.parent
records=json.loads((d/'inventory.json').read_text())['assembly']
start=w/'combined-20261219/reports/lab9-prepare/before.tsv'
original={line.split('\t')[0] for line in start.read_text().splitlines()}
groups={'core':[], 'extras':[], 'board':[]}
for rec in records:
    n=rec['name']
    if n=='jolla-camera':g='extras'
    elif n in original:g='core'
    elif rec['group'] in ('private-board','private-kernel'):g='board'
    else:g='extras'
    groups[g].append(rec['sha256']+'.rpm')
if list(map(len,groups.values()))!=[720,32,42]:raise ValueError({k:len(v) for k,v in groups.items()})
for k,files in groups.items():(d/(k+'.lst')).write_text(''.join(f+'\n' for f in sorted(files)))
print({k:len(v) for k,v in groups.items()})
