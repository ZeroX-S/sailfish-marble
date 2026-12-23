#!/usr/bin/env python3
"""Compare Mesa's generated build inputs and all linked object files."""
from pathlib import Path
from collections import Counter
import hashlib,json,re,sys
def file_hash(path):
    with path.open('rb') as f:return hashlib.file_digest(f,'sha256').hexdigest()
def check(v,m):
    if not v:raise ValueError(m)
def inventory(r):
    return {str(p.relative_to(r)):p for p in r.rglob('*') if p.is_file() and
        p.suffix in ('.o','.cc','.c','.h','.cpp','.json','.spv','.a','.inc')}
def compare(a,b):
    aa=inventory(a/'build/src');bb=inventory(b/'build/src')
    check(set(aa)==set(bb),'output set')
    diffs=[k for k in sorted(aa) if aa[k].read_bytes()!=bb[k].read_bytes()]
    libs=lambda p:{row.split()[1]:row.split()[0] for row in (p/'runtime.sha256').read_text().splitlines()}
    one,two=libs(a),libs(b)
    check(len(one)==6 and set(one)==set(two),'runtime library set')
    delta=[n for n in one if one[n]!=two[n]]
    return dict(inputs=len(aa),groups=dict(Counter(Path(k).suffix for k in aa)),changed=diffs,
                headers={k: [file_hash(aa[k]),file_hash(bb[k])] for k in sorted(aa) if k in
                    ['freedreno/isa/encode.h','freedreno/registers/adreno.xml.h','freedreno/registers/adreno/a6xx.xml.h']},
                differing_libraries=delta)
if __name__=='__main__':
    a,b=map(Path,sys.argv[1:]);print(json.dumps(compare(a,b),indent=2,sort_keys=True))
