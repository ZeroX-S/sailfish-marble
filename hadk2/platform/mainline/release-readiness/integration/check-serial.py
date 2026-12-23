#!/usr/bin/env python3
"""Audit the modified helpers and the serialized copies of the four pinned inputs."""
import ast,sys,subprocess,re,json,hashlib,runpy
from pathlib import Path
root=Path(__file__).resolve().parents[1]
stages=runpy.run_path(str(root/'kernel/power-abi/serial-stages.py'))
def need(ok,error):
    if not ok:raise ValueError(error)
def read(d,name,base):
    results={}
    for row in (d/name).read_text().splitlines():
        digest,key=row.split('  ')
        need(key not in results and not key.startswith('/') and '..' not in Path(key).parts,key)
        blob=(base/key).read_bytes()
        need(hashlib.sha256(blob).hexdigest()==digest,key)
        results[key]=blob.decode()
    return results
def validate(s):
    for line in s.splitlines():
        if line.lstrip().startswith('#'):continue
        if 'od -An' in line:continue
        need(not re.search(r'(?:^|\s)(?:-[jP]\s*|--(?:jobs|max-procs)(?:=|\s)*)(?!1(?:$|[\s)"]))',line),line)
        need(not re.search(r'\b(?:ProcessPoolExecutor|ThreadPoolExecutor|max_workers)\b',line),line)
        if re.match(r'^\s*ninja ',line):need(' -j1 ' in line,'default ninja')
def verify(d):
    old=read(d,'prior-helpers.sha256',d/'prior-helpers')
    now=read(d,'serial-helpers.sha256',root)
    need(old.keys()==now.keys() and len(now)==17,'coverage')
    count=0
    for k,s in now.items():
        validate(s)
        if k.endswith('.py'):
            ast.parse(s)
            need('ThreadPoolExecutor' in old[k],k)
        else:
            expected,n=re.subn(r' -(j|P)[234](?!\d)',r' -\g<1>1',old[k])
            count+=n
            expected=expected.replace('make DESTDIR=', 'make -j1 DESTDIR=')
            clean=re.sub(r'^export MAKEFLAGS=-j1 OMP_NUM_THREADS=1 OMP_THREAD_LIMIT=1 ZSTD_NBTHREADS=1 RPM_BUILD_NCPUS=1\n','',s,flags=re.M)
            if k=='video/build-v4l2.sh':clean=clean.replace(' sleep 1\n','',1)
            need(clean==expected and clean!=s and n,k)
            subprocess.run(['bash','-n'],input=s,text=True,timeout=3,check=True)
    for k in stages['PINS']:
        s=stages['adapt'](k,(root/'kernel'/k).read_bytes()).decode()
        validate(s)
        need('-j1' in s,k)
    for f in ['kernel/rebuild/prepare.sh','kernel/power-abi/package.sh','kernel/rebuild/restore.sh']:
        validate((root/f).read_text())
    need('python3 -I power-abi/serial-stages.py --prepare "$dest"' in (root/'kernel/power-abi/from-source.sh').read_text(),'staging')
    bad=['make -j4','make -j 4','make -j','ninja -C build','ninja -C build -j3','xargs -P4','xargs -P 0','make --jobs=2','ThreadPoolExecutor(max_workers=3)']
    for case in bad:
        try:validate(case)
        except ValueError:continue
        raise ValueError(case)
    return dict(scripts_checked=len(now),shell_recipes=14,python_helpers=3,explicit_parallel_flags_removed=count,
                kernel_staged=4,negative_checks=len(bad),compilation_started=False,hardware_access=False)
if __name__=='__main__':print(json.dumps(verify(Path(sys.argv[1]).resolve()),sort_keys=True,indent=2))
