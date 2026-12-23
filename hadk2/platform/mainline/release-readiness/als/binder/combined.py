#!/usr/bin/env python3
"""Observe the same captured light event in isolated QLight, QAmbientLight and MCE."""
import tarfile,io,os,subprocess,sys,re
from pathlib import Path
from scoped import scoped,sha,need,replace
from policy_trial import CANDIDATE

def combined(d):
    original=d.parent/'sensor-events-20261219'
    ref=original/'pkg-sensor1.tar'
    need(sha(ref.read_bytes())=='e6bd3e48b3458fedab73989207b42def83d22296874708cddd1ad3f33bc617c7','policy harness')
    with tarfile.open(ref,'r:') as a:
        inner=a.extractfile('inner.sh').read().decode()
        view=a.extractfile('view.sh').read().decode()
        observer=a.extractfile('marble-light-check.so').read()
    need(sha(observer)=='13df473e44209d3491db8d716ab0a914823679b913d74f1101ec5e7a895249e0','observer')
    addon=view[view.index('mkdir -p "$r/etc/mce"'):view.index('cp /etc/mce/93-marble-memory.ini')]
    addon=replace(addon,'cp mce-private ', 'cp "$r/run/extract/usr/libexec/marble-als/mce" ')
    first=inner[inner.index('# Only run after'):inner.index('for n in 1 2 3 4 5 6 7 8 9;do')]
    need(CANDIDATE in first,'MCE identity')
    first=replace(first,'sleep 2\n','sleep .65\n')
    last=inner[inner.index('kill -0 "$mce";kill -0 "$fw"'):inner.index('kill -TERM "$fw"')]
    raw,program=scoped(d)
    with tarfile.open(fileobj=io.BytesIO(raw)) as t:
        files={e.name:t.extractfile(e).read() for e in t if e.name!='SHA256SUMS'}
    files['marble-light-check.so']=observer
    files['view.sh']=replace(files['view.sh'].decode(),'exec env -i PATH=',addon+'exec env -i PATH=').encode()
    client=files['inner.sh'].decode()
    client=replace(client,' for n in $(seq 1 12);do',first+' for n in $(seq 1 12);do')
    client=replace(client,' cat /run/qt.log\n sleep .4',''' cat /run/qt.log
 # Wait out the last MCE lease too. Do not release anyone else's session.
 for tick in $(seq 1 45);do
  if grep -q '^als_observe=36|' /run/mce.log;then break;fi
  kill -0 "$mce"
  sleep .10
 done
 grep -q '^als_observe=36|' /run/mce.log ||exit 72
 echo "policy_complete=36|wait_steps=$tick"
'''+last+' sleep .4')
    files['inner.sh']=client.encode()
    for key in ['inner.sh','view.sh','outer.sh']:
        subprocess.run(['sh','-n'],input=files[key],check=True,timeout=3)
    files['SHA256SUMS']=''.join(sha(b)+'  '+k+'\n' for k,b in sorted(files.items())).encode()
    buf=io.BytesIO()
    with tarfile.open(fileobj=buf,mode='w',format=tarfile.USTAR_FORMAT) as out:
        for k,b in sorted(files.items()):
            row=tarfile.TarInfo(k);row.size=len(b);row.mode=0o600
            out.addfile(row,io.BytesIO(b))
    data=buf.getvalue()
    return data,replace(program,sha(raw),sha(data))
if __name__=='__main__':
    os.umask(0o077)
    d=Path(sys.argv[1]).resolve();tag=sys.argv[2]
    need(re.fullmatch('combined[0-9]+',tag),tag)
    data,script=combined(d)
    for ext,b in [('tar',data),('sh',script.encode())]:
        with (d/(tag+'.'+ext)).open('xb') as f:f.write(b)
    print(tag,len(data),sha(data))
