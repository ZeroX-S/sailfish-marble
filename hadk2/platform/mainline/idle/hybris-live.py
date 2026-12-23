"""Generate a coordinated live transaction for only the six matched packages."""
import sys,subprocess,json,hashlib,tarfile
from pathlib import Path
here=Path(__file__).resolve().parent
def require(ok,why):
    if not ok:raise ValueError(why)
def output(d,mode):
    require(mode in ('preflight','apply','restore','verify'),'mode')
    data=d.parent/'hybris-full-20261219'
    archive=data/'hybris-trial.tar'
    require(hashlib.sha256(archive.read_bytes()).hexdigest()=='1a6da14fc3fe3757d2b01a533d312c2a4e4bcdd55b299cc251ed0aa4276150af','archive')
    records=json.loads((data/'pkg01/records.json').read_text())
    with tarfile.open(archive) as tar:
        require(len(records)==6,'package count')
        for rec in records.values():
            b=tar.extractfile('new/'+rec['nevra']+'.rpm').read()
            require(hashlib.sha256(b).hexdigest()==rec['sha256'],'build identity')
    abi=json.loads((data/'pkg01/runtime-abi.json').read_text())
    require(abi['exports']==2582 and len(abi['files'])==21,'exports')
    changed=[v for k,v in abi['files'].items() if v['old']!=v['new']]
    require(len(changed)==1 and changed[0]['libs_gain']==['libgralloc.so.1'] and not changed[0]['changed'],'dependencies')
    evidence=(d/'hybris-current-20261219-184719.log').read_text()
    for row in ['rollback=verified|package_headers=798|files=stock','summary=fixed|ok=21|failed=0','summary=rollback|ok=20|failed=1','dispatch=pass|cycles=64','cleanup=0']:require(row in evidence,row)
    recipe=(here.parent/'release-readiness/hybris/full/phone.sh').read_text()
    body=recipe[recipe.index('echo mode="$mode"'):recipe.index('if [ "$3" = 13 ];then\n if [ "$mode" = fixed ]')]
    require('probe "$PWD/buffer"' in body and 'mount ' not in body,'client boundary')
    cmd=(here/'hybris-live.sh').read_text().replace('CLIENT_BODY',body).replace('action=preflight','action='+mode)
    subprocess.run(['sh','-n'],input=cmd,text=True,check=True)
    return cmd
if __name__=='__main__':print(output(Path(sys.argv[1]),sys.argv[2] if len(sys.argv)>2 else 'preflight'))
