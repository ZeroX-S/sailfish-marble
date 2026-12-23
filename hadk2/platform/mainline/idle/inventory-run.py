from inventory import derive,here,require
import sys,hashlib,io,tarfile,base64,subprocess
from pathlib import Path
def render(d,mode):
    require(mode in ('trial','install','undo'),'mode')
    files={'inventory.rpm':(d/'pack2/inventory.rpm').read_bytes(),
        'qmlscene':(d.parent/'gallery-20261219/qmlscene').read_bytes(),
        'control.qml':(here/'Control.qml').read_bytes(),
        'test.sh':(here/'inventory-check.sh').read_bytes(),
        'view.sh':(here/'inventory-view.sh').read_bytes()}
    sha=lambda b:hashlib.sha256(b).hexdigest()
    require(sha(files['inventory.rpm'])=='9d36d37c3387aa48a1866c31bd40b4212e1d40c37811778e8d4e30acfcced0c2','package')
    require(sha(files['qmlscene'])=='870b160a858bb0b7492ee5a65af999cd135197e7a099c1d981ee321265ba3112','runner')
    for name,value in derive(d).items():
        require((d/'pack2'/name).read_bytes()==value,'mismatch: '+name)
    if mode=='install':
        require(any('trial=pass|installed_and_removed=1|unchanged=796\ncleanup=0' in p.read_text() for p in d.glob('channel-view-*.log')),'private trial')
    files['manifest']=''.join(sha(b)+'  '+name+'\n' for name,b in files.items()).encode()
    data=io.BytesIO()
    with tarfile.open(fileobj=data,mode='w') as archive:
        for n,b in files.items():
            info=tarfile.TarInfo(n);info.size=len(b);info.mode=0o600
            archive.addfile(info,io.BytesIO(b))
    script=(here/'inventory-run.sh').read_text().replace('INVENTORY_MODE',mode).replace('ARCHIVE_DATA',base64.encodebytes(data.getvalue()).decode().strip()).replace('MANIFEST_HASH',sha(files['manifest']))
    for b in [script.encode(),files['test.sh'],files['view.sh']]:subprocess.run(['sh','-n'],input=b,check=True)
    return script
if __name__=='__main__':print(render(Path(sys.argv[1]).resolve(),sys.argv[2]))
