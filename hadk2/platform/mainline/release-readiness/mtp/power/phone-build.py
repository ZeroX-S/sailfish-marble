#!/usr/bin/env python3
"""Build the component on a boot-pinned phone, in a disposable ARM64 Linux view.
The host processes regular files only. No installation or service control."""
from pathlib import Path
import os,sys,hashlib,io,shlex,subprocess,json,tarfile,tempfile,base64,re
here=Path(__file__).resolve().parent
def need(ok,name):
    if not ok:raise ValueError(str(name))
def sha(file):
    with file.open('rb') as fd:return hashlib.file_digest(fd,'sha256').hexdigest()
def source(folder,src):
    for path,pin in [(src,'5c97987c19387f153003bb57aa722a891e868d9b'),(src/'dbus-gmain','d42176ae4763e5288ef37ea314fe58387faf2005')]:
        def git(*args):return subprocess.check_output(['git','-C',str(path),*args])
        need(git('rev-parse','HEAD').decode().strip()==pin and not git('status','--porcelain'),'upstream')
        for name in git('ls-files').decode().splitlines():
            if (name.endswith(('.h','.c')) and name.startswith(('src/','dbus-gmain.'))) or name in ('LICENSE','COPYING','config-static.h'):
                file=path/name;dst=folder/file.relative_to(src)
                need(not file.is_symlink() and file.is_file() and '..' not in dst.parts,'source')
                dst.parent.mkdir(mode=0o700,parents=True,exist_ok=True)
                dst.write_bytes(file.read_bytes())
    for patch in [here.parent/'modes.patch',here/'type-c.patch']:
        subprocess.run(['git','apply','--whitespace=nowarn',str(patch)],cwd=folder,check=True)
    spec=here/'usb-modes.spec'
    if spec.exists():
        (folder/spec.name).write_bytes(spec.read_bytes())
        (folder/'95-marble-profiles.conf').write_bytes((here.parent/'95-marble-profiles.conf').read_bytes())

def collect(d,dest,binding):
    meta=d/'tool-inputs.json'
    need(sha(meta)=='58c3cb78fac30c989677c469ef7d3c173f141665042777feca19e550adc854bb','tool inventory')
    s=json.loads(binding.read_text())
    need(s['boot_id']=='717ffe79-92d6-44ea-80ed-e52a7fd3abc7' and s['peer']=='192.168.3.103','phone binding')
    ssh=['ssh','-T','-i',s['key'],'-o','BatchMode=yes','-o','IdentitiesOnly=yes','-o','StrictHostKeyChecking=yes',
         '-o','UserKnownHostsFile='+s['known_hosts'],'-o','ConnectTimeout=6','-o','ServerAliveInterval=5','-o','ServerAliveCountMax=2','root@'+s['peer']]
    data=json.loads(meta.read_text())
    files={'tools/'+r['file']:d/'tools'/r['file'] for r in data.values()}
    need(len(files)==22 and all(sha(d/'tools'/r['file'])==r['sha256'] for r in data.values()),'tool hashes')
    src=dest/'source'
    source(src,d.parent/'mtp-20261219/upstream')
    for name in ['compile.sh','inside.sh','invoke.sh']:
        (dest/name).write_bytes((here/name).read_bytes())
        if name!='invoke.sh':files[name]=dest/name
    for file in src.rglob('*'):
        if file.is_file():files[str(file.relative_to(dest))]=file
    manifest=''.join(sha(p)+'  '+k+'\n' for k,p in sorted(files.items()))
    mf=dest/'inputs.sha256';mf.write_text(manifest);files[mf.name]=mf
    script=(dest/'invoke.sh').read_text().replace('MANIFEST_PIN',sha(mf))
    with tempfile.TemporaryFile(dir=dest) as stream:
        with tarfile.open(fileobj=stream,mode='w',format=tarfile.USTAR_FORMAT) as tar:
            for k,p in sorted(files.items()):
                need(not p.is_symlink() and p.is_file() and not k.startswith('/') and '..' not in k,k)
                header=tarfile.TarInfo(k);header.mode=0o600;header.size=p.stat().st_size
                with p.open('rb') as body:tar.addfile(header,body)
        need(stream.tell()<56000000,'unexpected size')
        stream.seek(0)
        run=subprocess.run(ssh+[shlex.join(['sh','-c',script])],stdin=stream,capture_output=True,timeout=175)
    raw=run.stdout.decode(errors='replace')
    err=run.stderr.decode(errors='replace')
    outputs={}
    def take(m):
        key=m[1];need(key not in outputs,'duplicate')
        outputs[key]=base64.b64decode(''.join(m[2].split()),validate=True)
        return 'returned='+key+'|bytes='+str(len(outputs[key]))+'\n'
    clear=re.sub(r'^output_begin=(usb_moded|usb_modes\.rpm)\n([A-Za-z0-9+/=\n]+?)^output_end=\1\n',take,raw,flags=re.M)
    need('output_begin=' not in clear,'incomplete binary transfer')
    (dest/'build.log').write_text(clear+err+'exit='+str(run.returncode)+'\n')
    print(clear+err,flush=True)
    need(run.returncode==0 and 'private_build_cleaned=yes|rc=0' in clear and 'usb_moded' in outputs,'build incomplete')
    for name,blob in outputs.items():
        need(0<len(blob)<400000 and hashlib.sha256(blob).hexdigest()+'  '+name in clear.splitlines(),name)
        (dest/name).write_bytes(blob)
if __name__=='__main__':
    os.umask(0o077)
    need(len(sys.argv)==5 and sys.argv[1]=='--build-tmpfs' and re.fullmatch('trial[0-9]+',sys.argv[3]),'usage: --build-tmpfs OUTPUT_DIR trialN BINDING')
    d=Path(sys.argv[2]).resolve()
    dest=d/sys.argv[3];dest.mkdir()
    collect(d,dest,Path(sys.argv[4]))

