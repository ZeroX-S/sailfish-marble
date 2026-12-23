"""Re-link only a split routing change against the same set of objects."""
from link import (prepare, HERE, raw, sha, need, Path, sys, re, os, json,
                  single, tempfile, subprocess, build, fcntl, invoke, make_sources)
from exercise import artifacts

def recipe(d,prior):
    ready=artifacts(d,prior)
    parts,source,_=make_sources(d)
    groups=json.loads(raw(d/prior/'groups.json'))
    _,data,body=prepare(d,groups)
    diff=raw(HERE/'0004-connman-split-default.patch')
    with tempfile.TemporaryDirectory(dir=d) as tmp:
        f=Path(tmp)/'src/connection.c';f.parent.mkdir()
        f.write_bytes(source['src/connection.c'])
        for opt in [[],['-R']]:
            subprocess.run(['git','apply','--whitespace=error',*opt,'-'],input=diff,check=True,cwd=tmp,timeout=5,
                env={**os.environ,'GIT_CEILING_DIRECTORIES':str(d)})
            if not opt:data['src/connection.c']=raw(f)
        need(raw(f)==source['src/connection.c']!=data['src/connection.c'],'gateway delta')
    data.pop('src/dns-systemd-resolved.c')
    body=single(body,'compile src/dns-systemd-resolved.c dns-control.o','compile src/connection.c connection-fixed.o')
    body=body[:body.index('link_connmand_candidate route-only')]+'''link_connmand_candidate original-dual all/src_dns-systemd-resolved.o inet-fixed.o vpn-fixed.o
echo "PREVIOUS  original-dual"|sha256sum -c -
# Keep the ordering of every object stable in the control and in the candidate.
cp connection-fixed.o all/src_connection.o
link_connmand_candidate split-fixed all/src_dns-systemd-resolved.o inet-fixed.o vpn-fixed.o
'''.replace('PREVIOUS',sha(ready['dual-fixed']))
    return parts,data,body
def candidate(d,name,prior='link2'):
    need(re.fullmatch(r'gateway[0-9]+',name),'version')
    directory=d/name
    parts,data,body=recipe(d,prior)
    need(raw(directory/'compile.sh').decode()==body,'recipe changed')
    manifest=raw(directory/'inputs.sha256').decode().splitlines()
    for k,v in data.items():
        need(sha(v)+'  source/'+k in manifest and raw(directory/'source'/k)==v,k)
    for k,f in parts.items():need(build.digest(f)+'  '+k in manifest,k)
    result=raw(directory/'split-fixed')
    log=raw(directory/'build.log').decode()
    need(sha(result)+'  split-fixed' in log.splitlines() and 'original-dual: OK\n' in log and
         'abi=split-fixed|public_names=equal|needed=equal|rpath=none|bind_now=yes\n' in log and
         'private_build_cleaned=yes|rc=0\n' in log and log.endswith('exit=0\n'),'native gateway')
    return result
if __name__=='__main__':
    os.umask(0o077)
    need(len(sys.argv)==4 and re.fullmatch(r'gateway[0-9]+',sys.argv[2]),'DIR gatewayN BINDING')
    d=Path(sys.argv[1]).resolve()
    with Path(build.__file__).open('rb') as lock:
        fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        parts,data,body=recipe(d,'link2')
        invoke(d,d/sys.argv[2],Path(sys.argv[3]),parts,data,body,['split-fixed'])
        candidate(d,sys.argv[2])
