#!/usr/bin/env python3
"""Acquire only the files in the pinned private installation inventory, or replay offline."""
import json,os,subprocess,shutil,tempfile,sys,hashlib,runpy,re
from pathlib import Path
here=Path(__file__).resolve().parent
prog=runpy.run_path(str(here/'catalog.py'));need=prog['need']
header=runpy.run_path(str(here.parents[1]/'board-packages/register.py'))['header']
def sha(path):
    with path.open('rb') as stream:return hashlib.file_digest(stream,'sha256').hexdigest()
def inspect(file,row):
    need(file.is_file() and not file.is_symlink() and file.stat().st_size==row['size'],file)
    need(sha(file)==row['sha256'],file)
    h=header(file)
    need(re.fullmatch('[0-9a-f]{40}',h),'header format')
    return h
def main(d,fetch=False):
    os.umask(0o077)
    data=prog['catalog'](d)
    need(data==json.loads((d/'catalog.json').read_text()),'catalog mismatch')
    need(len(data['packages'])==742 and data['total_bytes']==459903955,'unbounded download')
    out=d/'packages'
    if fetch:
        sig=subprocess.check_output(['bash',here/'run.sh','all'],text=True,timeout=50)
        need(sig==(d/'signed-all.log').read_text(),'index signature replay')
        out.mkdir(exist_ok=True,mode=0o700)
    need(out.is_dir() and not out.is_symlink(),'private directory')
    extras=d.parent/'integration-20261219/extra'
    def process(row):
        h=row['sha256'];dest=out/(h+'.rpm')
        if fetch and not dest.exists():
            src=extras/row['source'].rsplit('/',1)[1]
            with tempfile.TemporaryDirectory(dir=out) as sub:
                tmp=Path(sub)/'in.rpm'
                if src.is_file() and not src.is_symlink() and sha(src)==h:shutil.copyfile(src,tmp)
                else:
                    cmd=['curl','--disable','--limit-rate','1M','--proto','=https','--proto-redir','=https','-fsSL','--retry','2','--retry-delay','1',
                         '--connect-timeout','12','--max-time','120','--max-filesize',str(row['size']),'-o',str(tmp),row['source']]
                    rc=subprocess.run(cmd,stderr=subprocess.PIPE,text=True,timeout=380)
                    if rc.returncode:
                        print('fetch_failed',row['nevra'][0],rc.returncode,rc.stderr.strip()[-110:],file=sys.stderr,flush=True)
                        return None
                inspect(tmp,row)
                tmp.rename(dest)
        return dict(sha256=h,rpm_header=inspect(dest,row))
    result=[]
    for i,info in enumerate(map(process,data['packages']),1):
        if info:result.append(info)
        if i%50==0 or i==742:print(f'processed={i}|verified={len(result)}',file=sys.stderr,flush=True)
    need(len(result)==742,'missing verified files')
    counts={}
    for key in ('combined','handset'):
        delta=[r['nevra'][0] for r,item in zip(data['packages'],result) if r[key]!=item['rpm_header']]
        counts[key]=dict(verified_bytes=data['total_bytes'],verified_rpms=len(result),same_headers=len(result)-len(delta),other_headers=delta)
    print(json.dumps(dict(packages=result,totals=counts,independent_rpm_signature_verified=False),indent=2,sort_keys=True))
if __name__=='__main__':
    need(len(sys.argv)==2 or sys.argv[2:]==['--fetch'],'use [--fetch]')
    main(Path(sys.argv[1]).resolve(),len(sys.argv)>2)
