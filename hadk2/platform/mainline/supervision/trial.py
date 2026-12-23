"""Make a private package trial and extract the actual inserted sections."""
from pack import *
import tarfile,io
pin='264027523efee88a62d72be9a7e22ff2cb26df2cca0481a7b571c160b8e443e2'
def payload(d):
    binary=d/'pack1/watch.rpm'
    need(digest(binary.read_bytes())==pin,'package')
    actual=build(d)
    expected=paths(actual)
    listing=subprocess.check_output(['bsdtar','-tf',binary],text=True,timeout=5)
    need(sorted(k[1:] for k in listing.splitlines())==sorted([prefix,*expected]),'layout')
    for path,(name,mode,sha) in expected.items():
        data=subprocess.check_output(['bsdtar','-xOf',binary,'.'+path],timeout=4)
        need(digest(data)==sha and data==actual[name],name)
    files={'watch.rpm':binary.read_bytes(), 'layout':''.join(k+'\n' for k in sorted([prefix,*expected])).encode()}
    fragments=''
    for k in unitmap:
        script=actual[filename(k+'-body' if k in ('camera','vibrator') else k)].decode()
        pattern=r'^ *# Begin Marble passive supervision\n.*?^ *# End Marble passive supervision\n'
        match,=re.findall(pattern,script,re.M|re.S)
        need(textwrap.dedent(match)==extension(k),k)
        fragments+=digest(match.encode())+'  '+k+'.watch\n'
    files['fragments']=fragments.encode()
    for k in ['namespace.sh','select.sh','run-cases.sh','fixture.sh']:
        checksh((here/k).read_text());files[k]=(here/k).read_bytes()
    return files
def render(d):
    files=payload(d)
    files['manifest']=''.join(digest(v)+'  '+k+'\n' for k,v in sorted(files.items())).encode()
    blob=io.BytesIO()
    with tarfile.open(fileobj=blob,mode='w',format=tarfile.USTAR_FORMAT) as tf:
        for name,b in sorted(files.items()):
            item=tarfile.TarInfo(name);item.mode=0o600;item.size=len(b)
            tf.addfile(item,io.BytesIO(b))
    data=blob.getvalue()
    script=(here/'common.sh').read_text()+(here/'trial.sh').read_text().replace('ARCHIVE',digest(data)).replace('RECEIPT',digest(files['manifest']))
    checksh(script)
    return data,script
if __name__=='__main__':
    os.umask(0o077)
    d=Path(sys.argv[1]).resolve();tag=sys.argv[2]
    need(d.name=='supervision-20261219' and re.fullmatch(r'trial[0-9]+',tag),'scope')
    data,script=render(d)
    for ext,v in [('tar',data),('sh',script.encode())]:
        with (d/(tag+'.'+ext)).open('xb') as out:out.write(v)
