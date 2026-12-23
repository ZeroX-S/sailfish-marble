#!/usr/bin/env python3
"""Transfer only unit text and a path checker. Never extract the slot client."""
import sys,hashlib,subprocess,io,tarfile,os,json,re
from pathlib import Path
HERE=Path(__file__).resolve().parent
sys.path.insert(0,str(HERE.parent/'standalone'))
from rpmfiles import table,files,need
BOOT='717ffe79-92d6-44ea-80ed-e52a7fd3abc7'
U='marble-ab-mark-successful.service'
PATH='/etc/systemd/system/'+U
LINK='/etc/systemd/system/graphical.target.wants/'+U
MARK=PATH+'.d/99-offline-trial.conf'
CLIENT='/usr/libexec/marble-official/ab/marble-ab-mark-successful'
UNIT_SHA='e1f1fce8e1c7d506da0266a321b4d58c87d5535ebc92c9f6bdcbc20475c74c4a'
CLIENT_SHA='c582306fcaec8eba711c1826bb94200c948c4d3466a896aea8cbef61c337da19'
BINARY='82fcc2d3fd042cc133344a6dfc1201c60c395783a461f70352bf0959af30d5d0'
PACKAGES={'old':('old/adaptation-marble-halium-official-std-0.1-19.aarch64.rpm','40293fe248758b8fedf5c76a280ab097ca4a20905d5c7078f7bc1d687635cc06'),
          'new':('board/adaptation-marble-halium-official-std-0.1-19.hadk2.2.aarch64.rpm','846b7e9e95175fb0a015e9d22ef9fc373def84203314cf2e2a535dcfe6d265f4')}
def sha(b):return hashlib.sha256(b).hexdigest()
def checked(f,pin):
    obj=f.read_bytes()
    need(not f.is_symlink() and sha(obj)==pin,f)
    return obj
def unit(rpm):
    fp=io.BytesIO(rpm)
    need(fp.read(96)[:4]==bytes.fromhex('edabeedb'),'RPM')
    sig,_=table(fp);fp.seek((-fp.tell())%8,1)
    tags,header=table(fp)
    need(sig(269)==[header],'header')
    listing={p:(m,t,h) for p,m,t,h,f in files(tags)}
    need(listing[LINK]==(0o120777,'../'+U,'') and listing[PATH]==(0o100644,'',UNIT_SHA),'unit files')
    need(listing[CLIENT]==(0o100755,'',CLIENT_SHA) and not any(k.startswith(PATH+'.d/') for k in listing),'no guard in raw RPM')
    body=subprocess.run(['bsdtar','-xOf','-','.'+PATH],input=rpm,timeout=7,check=True,capture_output=True).stdout
    need(sha(body)==UNIT_SHA and b'ConditionPathExists=' not in body,'unit contents')
    return body
def inputs(d):
    w=d.parent
    layout=json.loads(checked(w/'standalone-20261219/layout.json','25861ae01cedb3dec2ee691841adebec1de92f3c68aadd7a8bfe4d91d0e6968f'))
    hold=layout['profile']['files'][MARK].encode()
    need(hold==b'[Unit]\nConditionPathExists=!/\n','baseline hold')
    result={'original.conf':hold,'condition':checked(d/'build1/condition',BINARY)}
    with tarfile.open(w/'sensor-events-20261219/integration/mobile.tar','r:') as tar:
        for role,(name,digest) in PACKAGES.items():
            entry=tar.getmember(name)
            need(entry.size<8500000 and entry.isfile(),name)
            raw=tar.extractfile(entry).read()
            need(sha(raw)==digest,name)
            result[role+'.service']=unit(raw)
    return result
def pack(items):
    m=items.copy()
    m['SHA256SUMS']=''.join(sha(b)+'  '+k+'\n' for k,b in sorted(items.items())).encode()
    buf=io.BytesIO()
    with tarfile.open(fileobj=buf,mode='w',format=tarfile.USTAR_FORMAT) as t:
        for name,b in sorted(m.items()):
            obj=tarfile.TarInfo(name);obj.size=len(b);obj.mode=0o600;t.addfile(obj,io.BytesIO(b))
    return buf.getvalue()
if __name__=='__main__':
    os.umask(0o077)
    d=Path(sys.argv[1]).resolve()
    need(d.name=='confirmation-20261219' and re.fullmatch('trial[0-9]+',sys.argv[2]),'DIR trialN')
    data=inputs(d)
    for f in ('protect.sh','test.sh','view.sh'):data[f]=(HERE/f).read_bytes()
    archive=pack(data)
    wrapper=(HERE/'entry.sh').read_text().replace('ARCHIVE_SHA',sha(archive))
    for s in (wrapper.encode(),*(data[key] for key in data if key.endswith('.sh'))):
        subprocess.run(['sh','-n'],input=s,check=True,timeout=2)
    out=d/sys.argv[2];out.mkdir()
    (out/'files.tar').write_bytes(archive)
    (out/'wrapper.sh').write_text(wrapper)
    for key in ('old.service','new.service','original.conf'):(out/key).write_bytes(data[key])
    print('trial',len(archive),sha(archive))
