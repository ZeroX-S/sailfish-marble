"""Package only the changes for a private rollback rehearsal."""
from pathlib import Path
import sys,tarfile,os
os.umask(0o077)
d=Path(sys.argv[1]).resolve()
f=d.parent/'hybris-full-20261219'
with tarfile.open(d/'reverse.tar','x',format=tarfile.USTAR_FORMAT) as tf:
    for key,src in [('hybris.tar',f/'hybris-trial.tar'),('egl.rpm',f/'egl2/adaptation-marble-egl-subdriver-0.1-1.noarch.rpm'),('ims.rpm',d/'pack1/events.rpm'),('inventory.rpm',d/'pack2/inventory.rpm'),('als.rpm',d/'als2/current.rpm'),('previous.rpm',d/'als2/old.rpm')]:
        entry=tarfile.TarInfo(key);entry.mode=0o600;entry.size=src.stat().st_size
        with src.open('rb') as stream:tf.addfile(entry,stream)
