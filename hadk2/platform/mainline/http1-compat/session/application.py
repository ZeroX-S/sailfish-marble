"""One additional C unit. No audio, media stack or UI; only an in-memory lab client/server."""
from releases import Path,os,sys,release
here=Path(__file__).resolve().parent
sys.path.insert(0,str(here.parents[1]/'wifi-control/tunnel/daemon'))
from native import make_sources,invoke,build,need,sha,raw,fcntl,re
def script():
    return (here/'compile.sh').read_text()
def build_one(d,tag,binding):
    need(re.fullmatch('build[0-9]+',tag),'new trial')
    with Path(build.__file__).open('rb') as lock:
        fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        devel=release(d)['libsoup3-devel']
        old,_,_=make_sources(d.parent/'connmand-20261220')
        tools={k:v for k,v in old.items() if not (d.parent/'connmand-20261220/headers') in v.parents}
        need(len(tools)==13,'toolchain input')
        tools['tools/'+devel.name]=devel
        invoke(d,d/tag,binding,tools,{'session.c':raw(here/'session.c')},script(),['session'])
def built(d,tag):
    root=d/tag
    need(re.fullmatch('build[0-9]+',tag),'build')
    dev=release(d)['libsoup3-devel']
    data=raw(root/'session')
    need(raw(root/'compile.sh').decode()==script() and raw(root/'source/session.c')==raw(here/'session.c'),'client source')
    files=raw(root/'inputs.sha256').decode().splitlines()
    for k,v in [('tools/'+dev.name,dev),('source/session.c',here/'session.c'),('compile.sh',here/'compile.sh')]:
        need(sha(raw(v))+'  '+k in files,'source mismatch')
    log=raw(root/'build.log').decode()
    need(sha(data)+'  session' in log.splitlines() and 'private_build_cleaned=yes|rc=0' in log and log.endswith('exit=0\n') and
        'libsoup-3.0.so.0' in log and data[18:20]==b'\xb7\x00','native ARM64')
    return data
if __name__=='__main__':
    os.umask(0o077)
    need(len(sys.argv)==4,'DIR buildN BINDING')
    build_one(Path(sys.argv[1]).resolve(),sys.argv[2],Path(sys.argv[3]))
