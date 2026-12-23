from pathlib import Path
import hashlib,tarfile,sys
d=Path(sys.argv[1]);p='adaptation-marble-mce-memory-0.1-'
with tarfile.open(d/'psi-update.tar','w',format=tarfile.USTAR_FORMAT) as out:
    for root,rev,h in [(d.parents[1]/'adaptation-rc1-20261218/output','1','2b5051ac1af0f13d99546c614f241a42948a7021e853b90f3cb5c16a7e1fed1f'),
                       (d,'2','28dd5acdd5bf725f121e5c3222532db36a07ddc38b3857a0d8bbfad3626dcee6')]:
        rpm=root/(p+rev+'.aarch64.rpm')
        if hashlib.sha256(rpm.read_bytes()).hexdigest()!=h:raise ValueError(rpm)
        info=tarfile.TarInfo(rpm.name)
        info.size=rpm.stat().st_size; info.mode=0o600;info.mtime=1797552000
        with rpm.open('rb') as stream:out.addfile(info,stream)
print(hashlib.sha256((d/'psi-update.tar').read_bytes()).hexdigest())
