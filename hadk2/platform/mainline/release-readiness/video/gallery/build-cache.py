#!/usr/bin/env python3
"""Serial, two-file library build. No install or global library configuration."""
from run import need,sha,here,Path,os,sys,re,subprocess
import json,tarfile,difflib,fcntl
sys.path.insert(0,str(here.parents[1]/'als/events'))
import build
LIB='libnemothumbnailer-qt5.so.1'
TAR='nemo-qml-plugin-thumbnailer-1.0.12'
CPP='nemothumbnailcache.cpp'
def check(p,h):
    b=p.read_bytes()
    need(not p.is_symlink() and sha(b)==h,p)
    return b
def original(d):
    src=d/'upstream'/(TAR+'.tar.gz')
    check(src,'52db76fd567971055646e6b70eb43d1b9d70ab52c06793f5b7e18429e9160279')
    result={}
    with tarfile.open(src,'r:gz') as tar:
        for name in ('nemoimagemetadata.cpp','nemothumbnailcache.cpp','nemoimagemetadata.h','nemothumbnailcache.h','nemothumbnailexports.h'):
            key=TAR+'/src/lib/'+name
            entry=tar.getmember(key)
            need(entry.isfile() and entry.size<30000,key)
            result[name]=tar.extractfile(entry).read()
            need((d/'upstream'/key).read_bytes()==result[name],key)
    return result
def derive(d):
    files=original(d)
    old=files[CPP].decode()
    pattern='    if (info.exists() && info.lastModified() >= QFileInfo(id).lastModified()) {'
    fix='''    // A missing source has no valid mtime. Never return an orphaned
    // preview as a successful request after the original was moved.
    const QFileInfo source(id);
    if (source.isFile() && source.isReadable() && source.lastModified().isValid()
            && info.exists() && info.lastModified() >= source.lastModified()) {'''
    need(old.count(pattern)==1,'cache access')
    new=old.replace(pattern,fix)
    key='src/lib/'+CPP
    patch=''.join(difflib.unified_diff(old.splitlines(True),new.splitlines(True),'a/'+key,'b/'+key))
    files[CPP]=new.encode()
    return files,patch
def parts(d):
    base=d.parent/'confirmation-20261219/build1/inputs.sha256'
    inputs=check(base,'daf0c9b7ccb2d9be6c956f25c154c377e2d1d4e9d0f256b4b3d9dc8110e0bc2f').decode()
    tools={}
    for line in inputs.splitlines():
        h,n=line.split()
        if n.startswith('tools/'):
            p=d.parent/'usb-supply-20261219'/n
            need(build.digest(p)==h and not p.is_symlink(),p)
            tools[n]=p
    for p,h,deps in [(d.parent/'sensor-events-20261219/headers.json','58a0efc24df1e3ea79810781a4e6a7b069fd58d02afcb17d684f675a64326e54',
         ['gcc-c++','libstdc++-devel','qt5-qtcore-devel','qt5-qtdbus-devel']),
         (d/'extra.json','cc85a138f6c81e1c69cbf4a2a7a015807867e75729db2db6c795c69a28b28235',['qt5-qtgui-devel','mlite-qt5-devel'])]:
        data=json.loads(check(p,h))
        for name in deps:
            row=data[name]
            f=p.parent/'headers'/row['file']
            need(f.stat().st_size==row['size'] and not f.is_symlink() and build.digest(f)==row['sha256'],f)
            tools['tools/'+f.name]=f
    need(len(tools)==17,'tool inputs')
    return tools
def scripts():
    need(build.digest(Path(build.__file__))=='0bd54366aa8d73c24ac0370e67fd4739ba67f343392ff4f7c5e26f2ccdff0545','environment')
    build.names=[LIB]
    a,b=build.scripts()
    b=b.replace('size=448m','size=352m').replace(' rm "$r/in.cpio"', ' rm "$r/in.cpio"\n sleep 0.5')
    need('size=352m' in b and 'sleep 0.5' in b and 'taskset -c 0 nice -n 19' in a,'pace')
    return a,b
def main():
    os.umask(0o077)
    d=Path(sys.argv[2]).resolve()
    need(d.name=='gallery-20261219' and os.getuid()!=0,'workspace')
    files,diff=derive(d)
    if sys.argv[1]=='--diff':
        print(diff,end='')
        return
    need(diff==(here/'0001-nemo-skip-missing-original.patch').read_text(),'patch')
    if sys.argv[1]=='--check':
        print(json.dumps({k:sha(v) for k,v in files.items()},sort_keys=True,indent=2))
        return
    need(len(sys.argv)==5 and re.fullmatch('build[0-9]+',sys.argv[3]) and sys.argv[1]=='--build','--build dir buildN binding')
    with Path(build.__file__).open('rb') as lock:
        fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        out=d/sys.argv[3];out.mkdir()
        items=parts(d)
        for k,b in files.items():
            p=out/k;p.write_bytes(b);items['source/'+k]=p
        ext,inner=scripts()
        build.submit(build.transport(Path(sys.argv[4])),out,items,ext,inner,here/'compile.sh')
if __name__=='__main__':main()
