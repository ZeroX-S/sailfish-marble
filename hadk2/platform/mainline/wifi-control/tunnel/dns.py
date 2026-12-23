"""Patch the matching upstream resolver and exercise its table callbacks on the handset."""
from plugin import here,build,Path,sys,os,fcntl,sha,need,re,subprocess,json,tempfile
def patched(d):
    name='src/dns-systemd-resolved.c'
    pkg=d/'connman-debugsource-1.40+git44-1.50.1.jolla.aarch64.rpm'
    need(sha(pkg.read_bytes())=='cc6ccfe47ec0a17a240c655df7632295c4f2e5264e21b0d1662802f076b1fa75','source ID')
    original=subprocess.check_output(['bsdtar','-xOf',pkg,'./usr/src/debug/connman-1.40+git44-1.50.1.jolla.aarch64/'+name])
    need(sha(original)=='d1bbc6be708e6f8c1e723f65de06ee4c75d517f808bed87bdefaa8089f32b98e','resolver plugin')
    patch=(here/'0002-connman-remove-empty-dns-in-iterator.patch').read_bytes()
    with tempfile.TemporaryDirectory(dir=d) as tmp:
        f=Path(tmp)/name;f.parent.mkdir();f.write_bytes(original)
        for opt in ([],['-R']):
            subprocess.run(['git','apply','--whitespace=error',*opt,'-'],cwd=tmp,input=patch,check=True,env={**os.environ,'GIT_CEILING_DIRECTORIES':str(d)})
            if not opt:updated=f.read_bytes()
            else:need(f.read_bytes()==original,'source rollback')
    return original.decode(),updated.decode(),sha(patch)
def portion(src,a,b):return src[src.index(a):src.index(b,src.index(a))]
def generate(d):
    original,fixed,pin=patched(d)
    same=portion(original,'struct dns_interface {','static void setlinkdns_append(')+portion(original,'static bool is_empty(','\n/*')+portion(original,'struct interface_search_data {','static void toggle_interface_dns')
    parts={'data.inc':same.encode(),'trial.c':(here/'selection-model.c').read_bytes()}
    for label,src in (('prior',original),('candidate',fixed)):
        first=src.index('static ',src.index('static bool interface_index_match(')+20)
        logic=src[first:src.index('static void resolved_offline_mode(')]
        need('toggle_interface_dns' in logic and 'check_interface' in logic,'callback selection')
        call=re.findall(r'g_hash_table_foreach(?:_remove)?\(interface_hash, check_interface,\s*&search_data\);',src)
        need(len(call)==3 and len(set(call))==1,'three callers')
        logic+='\nstatic void '+label+'_walk(struct interface_search_data *data) {\n'+call[0].replace('&search_data','data')+'\n}\n'
        for name in ('toggle_interface_dns','check_interface'):logic=logic.replace(name,label+'_'+name)
        parts[label+'.inc']=logic.encode()
    return parts,dict(patch=pin,original=sha(original.encode()),fixed=sha(fixed.encode()),source_restored=True,full_rebuild=False,installed=False)
def run(d,slot,binding):
    need(d.name=='tunnel-20261220' and re.fullmatch('dns[0-9]+',slot) and os.getuid()!=0,'scope')
    with Path(build.__file__).open('rb') as lock:
        fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        files,record=generate(d)
        need(sha(Path(build.__file__).read_bytes())=='0bd54366aa8d73c24ac0370e67fd4739ba67f343392ff4f7c5e26f2ccdff0545','runner')
        out=d/slot;out.mkdir()
        build.names=['trial']
        ext,body=build.scripts()
        body=body.replace('size=448m','size=300m').replace(' rm "$r/in.cpio"',' rm "$r/in.cpio"\n sleep .5')
        selected=build.inputs(d.parent/'sensor-events-20261219',True)
        mf=d.parent/'confirmation-20261219/build1/inputs.sha256'
        need(sha(mf.read_bytes())=='daf0c9b7ccb2d9be6c956f25c154c377e2d1d4e9d0f256b4b3d9dc8110e0bc2f','compiler')
        keys={ln.split('  ')[1] for ln in mf.read_text().splitlines() if '  tools/' in ln}
        parts={k:v for k,v in selected.items() if k in keys or k.startswith('tools/glib2-devel-')}
        need(len(parts)==12,'compiler + headers')
        for name,value in files.items():
            f=out/name;f.write_bytes(value);parts['source/'+name]=f
        (out/'pins.json').write_text(json.dumps(record,sort_keys=True,indent=2)+'\n')
        build.submit(build.transport(binding),out,parts,ext,body,here/'model.sh')
if __name__=='__main__':
    os.umask(0o077);d=Path(sys.argv[1]).resolve()
    if len(sys.argv)==2:print(json.dumps(generate(d)[1],sort_keys=True,indent=2))
    else:run(d,sys.argv[2],Path(sys.argv[3]))
