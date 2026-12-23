"""Create the exact probe manifest. Only --run streams it to the pinned handset."""
from editor import here,need,sha,raw,os,Path,sys,re,build,fcntl
from pinned import transport
import shlex,subprocess
def bundle(d,mode,rpm=None):
    exe=raw(d/'build1/editor')
    need(sha(exe)=='d39e478b87a07b2962eb15f619c678e48555601262b72a0929cc8ccb309eac5f','fixture')
    need(mode in ('stock','test','rpm'),'mode')
    files={'editor':exe,'lab.sh':raw(here/'lab.sh'),'Keys.qml':raw(here/'Keys.qml')}
    if mode=='test':
        from generate import handlers
        files.update({'handlers/'+key:data for key,data in handlers(d).items()})
    if mode=='rpm':
        from generate import packages
        files.update(packages(d,rpm))
        files['transaction.sh']=raw(here/'transaction.sh')
    files['inputs.sha256']=''.join(sha(v)+'  '+k+'\n' for k,v in sorted(files.items())).encode()
    need(re.fullmatch(mode+'[0-9]+',rpm),'run tag')
    remote=(here/'invoke.sh').read_text().replace('RUN_TAG',rpm).replace('MANIFEST_SHA',sha(files['inputs.sha256'])).replace('MODE_SELECTED',mode)
    for name,content in {**files,'invoke.sh':remote.encode()}.items():
        if name.endswith('.sh'):subprocess.run(['sh','-n'],input=content,check=True,timeout=4)
    return files,remote
def go(d,tag,run):
    need(d.name=='keyboards-20261220' and not d.stat().st_mode&0o077 and re.fullmatch('(stock|test|rpm)[0-9]+',tag),'workspace')
    out=d/tag
    mode=re.sub('[0-9]','',tag)
    with Path(build.__file__).open('rb') as lock:
        fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        files,script=bundle(d,mode,tag)
        out.mkdir()
        (out/'invoke.sh').write_text(script)
        parts={}
        for name,data in files.items():
            f=out/name
            f.parent.mkdir(exist_ok=True,parents=True)
            f.write_bytes(data)
            parts[name]=f
        if not run:return
        args=transport(d)+[shlex.join(['sh','-c',script])]
        res=build.send_paced(args,parts,out)
        log=res.stdout.decode()+res.stderr.decode(errors='replace')+'exit='+str(res.returncode)+'\n'
        (out/'run.log').write_text(log)
        print(log)
        need(res.returncode==0 and 'keyboard_lab=ended|rc=0|production=unchanged|remaining=0' in log,'lab result')
if __name__=='__main__':
    os.umask(0o077)
    need(sys.argv[3:] in ([],['--run']),'DIRECTORY MODE[N] [--run]')
    go(Path(sys.argv[1]).resolve(),sys.argv[2],bool(sys.argv[3:]))
