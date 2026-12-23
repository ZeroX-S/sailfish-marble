#!/usr/bin/env python3
"""Inject explicit protocol cases via the private socket, never the HAL or a live bus."""
from pathlib import Path
import os,json,re,io,tarfile,sys
from prepare import assemble,sha,check,here

def fixture(d,source):
    packed,_=assemble(d,source)
    with tarfile.open(fileobj=io.BytesIO(packed)) as archive:
        data={f.name:archive.extractfile(f).read() for f in archive if f.name!='SHA256SUMS'}
    for f in list(data):
        if f.startswith('lib/') or f=='als-worker':data.pop(f)
    data['source-test.sh']=(here/'source-test.sh').read_bytes()
    def edit(k,old,new):
        s=data[k].decode()
        check(s.count(old)==1,(k,old))
        data[k]=s.replace(old,new).encode()
    edit('outer.sh','chmod 711 "$base" lib','chmod 711 "$base"')
    edit('outer.sh','chmod 755 als-worker lib/* light-reader','chmod 755 source-test.sh light-reader')
    edit('outer.sh',' LD_LIBRARY_PATH="$base/lib" MARBLE_ALS_TRACE=1 "$base/als-worker"', ' /bin/sh "$base/source-test.sh"')
    edit('outer.sh','for mode in missing stock patched absent prior both;do','for mode in both;do')
    edit('outer.sh','fixture_input=0','fixture_input=1')
    edit('inner.sh','/run/light-reader 2400','/run/light-reader 4350')
    edit('inner.sh','for n in 1 2 3;do','for n in $(seq 1 9);do')
    edit('inner.sh','light=1|ambient=1|ignored=0|active=0,0','light=10|ambient=6|ignored=0|active=0,0')
    data['SHA256SUMS']=''.join(sha(b)+'  '+k+'\n' for k,b in sorted(data.items())).encode()
    out=io.BytesIO()
    with tarfile.open(fileobj=out,mode='w',format=tarfile.USTAR_FORMAT) as archive:
        for k,b in sorted(data.items()):
            h=tarfile.TarInfo(k);h.size=len(b);h.mode=0o600
            archive.addfile(h,io.BytesIO(b))
    pack=out.getvalue()
    return pack,(here/'run.sh').read_text().replace('ARCHIVE_SHA',sha(pack))
if __name__=='__main__':
    os.umask(0o077)
    d=Path(sys.argv[1]);tag=sys.argv[2];check(re.fullmatch(r'bench[0-9]+',tag),'tag')
    b,s=fixture(d,d/'build8')
    for ext,a in [('tar',b),('sh',s.encode())]:
        with (d/f'{tag}.{ext}').open('xb') as fd:fd.write(a)
