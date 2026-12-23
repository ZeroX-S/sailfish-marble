#!/usr/bin/env python3
"""Assemble a pinned sensor-view test. Only the helper has access to SSC."""
from pathlib import Path
import sys,tarfile,hashlib,io,re,os
from headers import check,digest
here=Path(__file__).resolve().parent
PIN={'libalssensor-qt5.so':'5b3fd6d49b9af0f2723776df47f3ecf3c6eee280d82190aebe01d784471bdf96',
 'libqtsensors_sensorfw.so':'b9c2ec3a7350d16e16a192ec6c0ffdf32bd6fb86de4f4132314e7d468100a560',
 'als-worker':'ad30f6df67b24054c031754541abad3b4188a3edbcb4bbab8bc97baa80829801',
 'libmarblealsadaptor-qt5.so':'b15b5c3f93e041213af9c6eb91395f270601d46d98c679735dc55e3cabc5ecae',
 'light-reader':'bbd4c23cc700b95b0324ce07b2502655bf01ac30171d7fd79fa68c750f7baf68'}
def sha(b):return hashlib.sha256(b).hexdigest()
def assemble(d,root):
    previous=d.parent/'adaptation-rc1-20261218/als/pair'
    check(digest(previous/'ssc.sha256')=='c635c247cf9c7190825457775bbccc598a55e83439381723be83d3c27ffded3a','ssc manifest')
    values={}
    for f,h in PIN.items():
        b=(root/f).read_bytes()
        check(sha(b)==h,f)
        if f not in ('libalssensor-qt5.so','libqtsensors_sensorfw.so'):values[f]=b
    for f,h in [('current.rpm','6aa13852bdde1ec426edbf3463bd38be7475bd2d2f58e486cd6f8ccf018d25cf'),
                ('hadk2.rpm','e3d93725354bc6dc9e61ab5d7474912282182cf935333115cf899cc61f729284')]:
        check(digest(root/f)==h,f)
        values[f]=(root/f).read_bytes()
    old=previous.parent/'output/adaptation-marble-sensorfw-als-0.15.3-1.aarch64.rpm'
    check(digest(old)=='16eb517af3af8dff4cf7d1722a1d2af5723ab499a211f035f3006f5c22933e59','previous')
    values['previous.rpm']=old.read_bytes()
    for ln in (previous/'ssc.sha256').read_text().splitlines():
        h,k=ln.split()
        if k.startswith('lib/'):
            values[k]=(previous/k).read_bytes()
            check(sha(values[k])==h,k)
    values['Sensors.conf']=(here.parents[3]/'sensors/marble-qt-sensors.conf').read_bytes()
    for f in ('outer.sh','view.sh','inner.sh','transaction.sh'):values[f]=(here/f).read_bytes()
    values['SHA256SUMS']=''.join(sha(data)+'  '+k+'\n' for k,data in sorted(values.items())).encode()
    buf=io.BytesIO()
    with tarfile.open(fileobj=buf,mode='w',format=tarfile.USTAR_FORMAT) as t:
        for k,b in sorted(values.items()):
            info=tarfile.TarInfo(k);info.size=len(b);info.mode=0o600
            t.addfile(info,io.BytesIO(b))
    pack=buf.getvalue()
    return pack,(here/'run.sh').read_text().replace('ARCHIVE_SHA',sha(pack))
if __name__=='__main__':
    os.umask(0o077)
    d=Path(sys.argv[1]).resolve()
    tag,build=sys.argv[2:]
    check(re.fullmatch(r'probe[0-9]+',tag) and re.fullmatch(r'build[0-9]+',build),'name')
    raw,script=assemble(d,d/build)
    for ext,b in [('tar',raw),('sh',script.encode())]:
        with (d/f'{tag}.{ext}').open('xb') as stream:stream.write(b)

