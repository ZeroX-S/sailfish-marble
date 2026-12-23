#!/usr/bin/env python3
"""Pack distribution programs and their libraries for a RAM-only virt guest."""
import os,sys,subprocess,hashlib,tarfile,re
from pathlib import Path
d=Path.cwd()
assert d.name=='loopback' and d.parent.name=='fs-lab' and d.parent.parent.name.startswith('marble-kabi.')
st=d/'staging'
lib=st/'usr/lib/aarch64-linux-gnu'
env=dict(os.environ,LD_LIBRARY_PATH=':'.join(map(str,(lib,lib/'samba',st/'usr/lib/ganesha'))),LC_ALL='C')
files={}
def add(file,path):
    data=file.resolve(strict=True)
    assert data.is_file() and (data.is_relative_to(st) or data.is_relative_to('/usr/lib') or
                             str(data) in ('/etc/netconfig','/etc/rpc','/etc/protocols','/etc/services')),data
    assert not path.startswith('/') and '..' not in path.split('/') and ',' not in path
    assert path not in files or files[path]==data,(path,file)
    files[path]=data
bins=['usr/sbin/smbd','usr/bin/ganesha.nfsd','sbin/rpcbind']
for name in (*bins,'usr/lib/aarch64-linux-gnu/ganesha/libfsalmem.so'):
    f=st/name
    add(f,name)
    s=subprocess.check_output(['ldd',str(f)],text=True,env=env)
    assert 'not found' not in s,s
    for line in s.splitlines():
        row=line.split()
        if not row or row[0].startswith('linux-vdso'):continue
        path=Path(row[2] if '=>' in row else row[0])
        add(path,str(path.relative_to(st)) if path.is_relative_to(st) else str(path)[1:])
for path in (lib/'samba').rglob('*.so*'):
    if path.is_file():add(path,str(path.relative_to(st)))
for f in ['netconfig','rpc','protocols','services']:add(Path('/etc')/f,'etc/'+f)
for name in ('libnss_files.so.2','libnss_dns.so.2'):
    add(Path('/lib/aarch64-linux-gnu')/name,'lib/aarch64-linux-gnu/'+name)
with tarfile.open('servers.tar.gz','w:gz',compresslevel=3,dereference=True) as tar:
    for key,f in sorted(files.items()):
        info=tarfile.TarInfo(key)
        info.mode=0o755 if key in bins else 0o644
        info.size=f.stat().st_size
        with f.open('rb') as fd:tar.addfile(info,fd)
        print(hashlib.sha256(f.read_bytes()).hexdigest(),key)
