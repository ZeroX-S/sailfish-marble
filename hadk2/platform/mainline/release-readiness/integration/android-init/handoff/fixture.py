from pathlib import Path
import sys,re,os,tarfile,hashlib,io,subprocess
here=Path(__file__).resolve().parent
def need(ok,reason):
    if not ok:raise ValueError(reason)
def sha(b):return hashlib.sha256(b).hexdigest()
def produce(mode):
    need(mode in ('check','bare','battery','full','canonical','dual','deferred','named','split'),mode)
    files={k:(here/k).read_bytes() for k in ['view.sh','health.sh']}
    files['SHA256SUMS']=''.join(sha(v)+'  '+k+'\n' for k,v in files.items()).encode()
    f=io.BytesIO()
    with tarfile.open(fileobj=f,mode='w',format=tarfile.USTAR_FORMAT) as t:
        for k,v in files.items():
            info=tarfile.TarInfo(k);info.size=len(v);info.mode=0o600;t.addfile(info,io.BytesIO(v))
    data=f.getvalue()
    s=(here/'health-wrapper.sh').read_text().replace('INPUT_SHA',sha(data)).replace('HEALTH_CASE',mode)
    for source in (files['view.sh'],files['health.sh'],s.encode()):
        subprocess.run(['sh','-n'],input=source,timeout=3,check=True)
    return data,s
if __name__=='__main__':
    os.umask(0o077)
    d=Path(sys.argv[1]);tag=sys.argv[2]
    m=re.fullmatch('(check|bare|battery|full|canonical|dual|deferred|named|split)[0-9]+',tag);need(m,tag)
    blob,text=produce(m[1])
    for suffix,b in (('sh',text.encode()),('tar',blob)):
        with (d/(tag+'.'+suffix)).open('xb') as f:f.write(b)
    print(tag,len(blob),sha(blob))
