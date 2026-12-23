"""Build a fixed-purpose Qt session, no SSH or radio control on the host."""
from pathlib import Path
import sys,os,gzip,io,tarfile,hashlib,subprocess,json,re
HERE=Path(__file__).resolve().parent
def sha(b):return hashlib.sha256(b).hexdigest()
def need(ok,x):
    if not ok:raise ValueError(str(x))
def render(d,kind):
    need(kind in ('inspect','discovery','release'),'scenario')
    raw=(HERE/'Discovery.qml').read_text()
    need(raw.count('scenario: "inspect"')==1 and
         not re.search(r'[.](connectToDevice|connectDevice|pair|connectToService|removeDevice|disconnectFromDevice|address|name)\b',raw),'observer boundary')
    qml=raw.replace('scenario: "inspect"','scenario: "'+kind+'"').encode()
    scene=(d.parent/'gallery-20261219/qmlscene').read_bytes()
    need(sha(scene)=='870b160a858bb0b7492ee5a65af999cd135197e7a099c1d981ee321265ba3112','runner')
    parts={'qmlscene':scene,'Discovery.qml':qml}
    with io.BytesIO() as stream:
        with tarfile.open(fileobj=stream,mode='w',format=tarfile.USTAR_FORMAT) as t:
            for k,buf in parts.items():
                item=tarfile.TarInfo(k);item.size=len(buf);item.mode=0o700 if k=='qmlscene' else 0o600
                t.addfile(item,io.BytesIO(buf))
        data=stream.getvalue()
    text=(HERE/'session.sh').read_text()
    text=text.replace('KIND_SELECTED',kind).replace('TAR_HASH',sha(data)).replace('QML_HASH',sha(qml))
    subprocess.run(['sh','-n'],input=text,text=True,check=True)
    return data,text
if __name__=='__main__':
    os.umask(0o077)
    d=Path(sys.argv[1]).resolve()
    kind=sys.argv[2] if len(sys.argv)>2 else 'inspect'
    tag=sys.argv[3] if len(sys.argv)>3 else 'inspect1'
    need(d.name=='bluetooth-20261220' and re.fullmatch(kind+r'\d+',tag),'label')
    data,script=render(d,kind)
    for ext,data in (('tar',data),('sh',script.encode())):
        with (d/(tag+'.'+ext)).open('xb') as f:f.write(data)
