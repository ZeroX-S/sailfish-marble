"""Build the variant with the private Android diagnostic client first."""
from fixture import *
def render():
    orig,base=produce('full')
    body=(here/'health.sh').read_text()
    view=(here/'view.sh').read_text()
    for hook,addition in [('echo "launch_uptime=', 'wait-client.sh'),('dump first\n','client-end.sh')]:
        need(body.count(hook)==1,'unique phase')
        body=body.replace(hook,(here/addition).read_text()+'\n'+hook)
    body=body.replace('dump second\n','''dump second
[ "$(grep -cF 'Unable to set property "ctl.interface_start"' lab/hsm)" = 1 ]
echo 'queries_after_registration=2|new_interface_start=0'
''')
    files={'health.sh':body.encode(),'view.sh':view.encode(),'health-private.rc':(here/'health-private.rc').read_bytes()}
    files['SHA256SUMS']=''.join(sha(v)+'  '+k+'\n' for k,v in files.items()).encode()
    buf=io.BytesIO()
    with tarfile.open(fileobj=buf,mode='w',format=tarfile.USTAR_FORMAT) as t:
        for k,b in sorted(files.items()):
            i=tarfile.TarInfo(k);i.mode=0o600;i.size=len(b);t.addfile(i,io.BytesIO(b))
    data=buf.getvalue()
    program=base.replace(sha(orig),sha(data))
    need(sha(data) in program,'new bundle pin')
    subprocess.run(['sh','-n'],input=body,text=True,check=True,timeout=2)
    return data,program
if __name__=='__main__':
    os.umask(0o077)
    d=Path(sys.argv[1]);tag=sys.argv[2]
    need(re.fullmatch(r'first\d+',tag),tag)
    b,s=render()
    for ext,data in [('sh',s.encode()),('tar',b)]:
        with (d/(tag+'.'+ext)).open('xb') as f:f.write(data)
    print(tag,len(b),sha(b))
