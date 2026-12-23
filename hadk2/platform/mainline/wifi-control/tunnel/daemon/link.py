"""Link controls and new correspondents from the same four source groups."""
from native import (HERE, PARENT, make_sources, need, raw, sha, collect, single,
                    invoke, Path, subprocess, build, fcntl, os, sys, re, json)
from dns import patched
import tempfile
TARGETS=['route-only','dns-fixed','dual-fixed','route-view']
def revise(d,sources):
    diff=raw(HERE/'0003-connman-ipv6-link-prefix.patch')
    touched=['src/inet.c','plugins/vpn.c']
    with tempfile.TemporaryDirectory(dir=d) as work:
        paths={k:Path(work)/k for k in touched}
        for k,f in paths.items():
            f.parent.mkdir()
            f.write_bytes(sources[k])
        for opt in [[],['-R']]:
            subprocess.run(['git','apply','--whitespace=error',*opt,'-'],input=diff,check=True,
                cwd=work,env={**os.environ,'GIT_CEILING_DIRECTORIES':str(d)},timeout=5)
            if not opt:updated={k:raw(f) for k,f in paths.items()}
        need(all(raw(f)==sources[k] and raw(f)!=updated[k] for k,f in paths.items()),'reverse patch')
    src=updated['plugins/vpn.c']
    updated['link-prefix.inc']=src[src.index(b'static int ipv6_link_prefix('):src.index(b'static int add_network_route(')]
    return updated
def prepare(d,groups):
    parts,sources,rec=make_sources(d)
    data={k:v for k,v in sources.items() if k.endswith('.h') or k=='src/connman.ver'}
    need(len(groups)==4,'groups')
    for i,name in enumerate(groups,1):
        for k,body in collect(d,name,i,sources).items():
            need('all/'+k not in data,'duplicate output')
            data['all/'+k]=body
    data.update(revise(d,sources))
    data['src/dns-systemd-resolved.c']=patched(d.parent/'tunnel-20261220')[0].encode()
    data.update({k:raw(HERE/k) for k in ('route-view.c','mask-tests.c')})
    recipe=(HERE/'compile.sh').read_text().split('[ "$(wc -l <units)"')[0]+(HERE/'link.sh').read_text()
    return parts,data,recipe
def link(d,tag,binding,groups):
    need(re.fullmatch(r'link[0-9]+',tag),'new link output')
    parts,data,recipe=prepare(d,groups)
    invoke(d,d/tag,binding,parts,data,recipe,TARGETS)
    (d/tag/'groups.json').write_text(json.dumps(groups)+'\n')
if __name__=='__main__':
    os.umask(0o077)
    need(len(sys.argv)==8,'DIR linkN BINDING set1x set2x set3x set4x')
    with Path(build.__file__).open('rb') as lock:
        fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        link(Path(sys.argv[1]).resolve(),sys.argv[2],Path(sys.argv[3]),sys.argv[4:])
