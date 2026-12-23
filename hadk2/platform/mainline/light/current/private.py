"""Retest only the small display package with the 799-header production baseline."""
import runpy,tarfile,io,sys,os
from pathlib import Path
src=Path(__file__).resolve().parent.parent
sys.path.insert(0,str(src))
from live import pack,rep,sha,need
def bundle(d):
    prior=d.parent/'brightness-20261219'
    old,program=runpy.run_path(str(src/'package-trial.py'))['transaction'](prior)
    need(sha(old)=='0b5ce2d3ebb80c68f9e41377908c7b444ab89484569def657f2fff33c26dcf53' and
         sha(program.encode())=='f25b2cf02ac89877f172d0da6c2ba0047fdb46e9823f1d5005404c502f4d9f50','prior package transaction')
    with tarfile.open(fileobj=io.BytesIO(old)) as tar:
        files={m.name:tar.extractfile(m).read() for m in tar if m.name!='SHA256SUMS'}
    need(sha(files['display.rpm'])=='90add40ee10646d448c267239a30541002109e71e16abf93a89a91d4d5f0c05c','RPM')
    txn=files['txn.sh'].decode()
    txn=rep(txn,'87cd69b756c38152156a1c8c2e55d65eb102439e4995365f0136f17bc860c965','54d65b6a3caea6884d966c989b9713c8ba9f5d3db40b0644467c538a0f2029a3')
    txn=rep(txn,' = 799 ]',' = 800 ]')
    txn=rep(txn,'|rollback=798|','|rollback=799|')
    files['txn.sh']=txn.encode()
    program=rep(program,sha(old),'18fcba0f8a499bd102c4bdb3c02da23a82e293e6fa8d4002dd92a563e738e729')
    return pack(files,program)
if __name__=='__main__':
    os.umask(0o077)
    d=Path(sys.argv[1]).resolve()
    data,prog=bundle(d)
    for f,b in [('private.tar',data),('private.sh',prog.encode())]:
        with (d/f).open('xb') as out:out.write(b)
