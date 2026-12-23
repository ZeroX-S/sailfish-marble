#!/usr/bin/env python3
"""Build a tiny data-only mount and rollback experiment. No installation."""
import io,tarfile
from plan import *
def build(d):
    data,summary=results(d)
    for k,v in data.items():need((d/'candidate'/k).read_bytes()==v,k)
    need(json.loads((d/'candidate/changes.json').read_text())==summary,'changed policy')
    data['test-prepare.sh']=(here/'test-prepare.sh').read_bytes()
    data['SHA256SUMS']=''.join(sha(blob)+'  '+k+'\n' for k,blob in sorted(data.items())).encode()
    b=io.BytesIO()
    with tarfile.open(fileobj=b,mode='w',format=tarfile.USTAR_FORMAT) as t:
        for k,body in sorted(data.items()):
            info=tarfile.TarInfo(k);info.mode=0o600;info.size=len(body)
            t.addfile(info,io.BytesIO(body))
    raw=b.getvalue()
    plan=(here/'test-phone.sh').read_text().replace('ARCHIVE_SHA',sha(raw))
    for body in (plan.encode(),data['test-prepare.sh']):subprocess.run(['sh','-n'],input=body,check=True,timeout=4)
    need(len(raw)<100000 and 'lxc-start' not in plan,'scope')
    return raw,plan
if __name__=='__main__':
    os.umask(0o077)
    d=Path(sys.argv[1]).resolve()
    name=sys.argv[2]
    need(re.fullmatch('trial[0-9]+',name),name)
    raw,plan=build(d)
    for ext,b in [('tar',raw),('sh',plan.encode())]:
        with (d/(name+'.'+ext)).open('xb') as f:f.write(b)
    print(name,len(raw),sha(raw))
