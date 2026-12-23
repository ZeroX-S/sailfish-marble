"""Verify the complete Linux tree inside the tar. Never unfold case collisions
on macOS. Expose only metadata and 20 selected ELF files as QEMU inputs."""
import tarfile,json,hashlib,sys
from pathlib import Path

def verify(n,extract=False):
    out=n/'release-tree'
    if extract:out.mkdir(exist_ok=True)
    prefix='release-tree/'
    selected=set(json.loads((n/'early.json').read_text())['ordered'])|{'evdev.ko'}
    with tarfile.open(n/'release-tree.tar','r:') as tar:
        files={m.name:m for m in tar if m.isfile()}
        if len(files)!=len([m for m in tar if m.isfile()]):raise ValueError('duplicate tar entries')
        if any(m for m in tar if not (m.isfile() or m.isdir())):raise ValueError('unexpected links')
        checks=tar.extractfile(prefix+'SHA256SUMS').read()
        hashes={s.split('  ',1)[1]:s.split('  ',1)[0] for s in checks.decode().splitlines()}
        if len(hashes)!=len(checks.decode().splitlines()) or set(files)!={prefix+x for x in list(hashes)+['SHA256SUMS']}: raise ValueError('payload set mismatch')
        saved=0
        for k,h in hashes.items():
            p=Path(k)
            if p.is_absolute() or '..' in p.parts:raise ValueError(k)
            data=tar.extractfile(prefix+k).read()
            if hashlib.sha256(data).hexdigest()!=h:raise ValueError(k)
            keep=not k.endswith('.ko') or p.name in selected
            if keep:
                if k.endswith('.ko'):saved+=1
                dest=out/k
                if extract:
                    dest.parent.mkdir(parents=True,exist_ok=True)
                    dest.write_bytes(data)
                elif not dest.is_file() or dest.read_bytes()!=data:raise ValueError('wrong guest input: '+k)
        if saved!=20:raise ValueError('not all guest modules')
        if extract:(out/'SHA256SUMS').write_bytes(checks)
        elif (out/'SHA256SUMS').read_bytes()!=checks:raise ValueError('manifest changed')
        return hashes
if __name__=='__main__':
    n=Path(sys.argv[1]);hashes=verify(n,True)
    if not any(k.endswith('/xt_TCPMSS.ko') for k in hashes) or not any(k.endswith('/xt_tcpmss.ko') for k in hashes):sys.exit('missing case pair')
    print(f'validated_tar_files={len(hashes)}|modules={sum(k.endswith(".ko") for k in hashes)}|case_distinct=pass|extracted_for_guest=20')
