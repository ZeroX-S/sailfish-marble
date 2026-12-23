"""Small standalone build of the release VPN component plus its matching GResolv source.
Keep the standard name in the upstream patch. Give the private test plugin its own name.
"""
from pathlib import Path
from tools import sha,need,ET,gzip,os,sys,json,subprocess
import fcntl,tempfile,re
here=Path(__file__).resolve().parent
sys.path.insert(0,str(here.parents[1]/'release-readiness/als/events'))
import build
def inputs(d):
    need(d.name=='tunnel-20261220' and d.stat().st_mode&0o077==0,'dir')
    packages={}
    index=(d.parent/'signatures-20261219/jolla.primary.xml.gz').read_bytes()
    need(sha(index)=='a68bdeef9400b429886e734227930b0de676c7d48490a01848490858ed703214','Jolla')
    for entry in ET.fromstring(gzip.decompress(index)):
        if entry[0].text not in ('connman-debugsource','connman-devel'):continue
        rel=entry.find('{*}location').get('href')
        f=d/Path(rel).name
        need(rel=='oss/aarch64/'+f.name and f.is_file() and not f.is_symlink() and f.stat().st_size<900000 and
             sha(f.read_bytes())==entry.find('{*}checksum').text,'source or headers')
        packages[entry[0].text]=f
    source=packages['connman-debugsource'];headers=packages['connman-devel']
    need(sha(source.read_bytes())=='cc6ccfe47ec0a17a240c655df7632295c4f2e5264e21b0d1662802f076b1fa75' and
         sha(headers.read_bytes())=='e963612c79e5c92e8d9ce65c99a9c18e850f13c0aa988eabc3c94c3372fe2ceb','version')
    def member(path):
        return subprocess.check_output(['bsdtar','-xOf',source,'./usr/src/debug/connman-1.40+git44-1.50.1.jolla.aarch64/'+path],timeout=4)
    orig=member('plugins/vpn.c')
    need(sha(orig)=='7949016a54d3ca0455226822a204321d38b6af49839a74c14f7f81e10a86dc4d','VPN')
    patch=(here/'0001-connman-reset-vpn-route.patch').read_bytes()
    with tempfile.TemporaryDirectory(dir=d) as tmp:
        f=Path(tmp)/'plugins/vpn.c';f.parent.mkdir();f.write_bytes(orig)
        def apply(*args):
            subprocess.run(['git','apply','--whitespace=error',*args,'-'],input=patch,cwd=tmp,env={**os.environ,'GIT_CEILING_DIRECTORIES':str(d)},check=True)
        apply()
        fixed=f.read_bytes()
        apply('-R')
        need(f.read_bytes()==orig,'source reversal')
    before=b'CONNMAN_PLUGIN_DEFINE(vpn,'
    need(fixed.count(before)==1 and fixed.count(b'g_clear_pointer(&rt->')==3,'release delta')
    data={'vpn.c':fixed.replace(before,b'CONNMAN_PLUGIN_DEFINE(marble_vpn,'),
          'connman/provider.h':member('include/connman/provider.h'),
          'gresolv.c':member('gweb/gresolv.c'),'gweb/gresolv.h':member('gweb/gresolv.h')}
    need(sha(data['gresolv.c'])=='adc3900ab57afbb0c4cdef0b4d6da622166f44fbf9b650c4b809902a512b6089','resolver')
    return data,headers,dict(original=sha(orig),fixed=sha(fixed),rollback=True,patch=sha(patch),components={k:sha(v) for k,v in data.items()})
def run(d,tag,binding):
    need(re.fullmatch(r'build[0-9]+',tag) and os.getuid()!=0,'output')
    with Path(build.__file__).open('rb') as lock:
        fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        data,headers,info=inputs(d)
        builder=Path(build.__file__)
        need(sha(builder.read_bytes())=='0bd54366aa8d73c24ac0370e67fd4739ba67f343392ff4f7c5e26f2ccdff0545','single job toolchain')
        out=d/tag;out.mkdir()
        toolset=build.inputs(d.parent/'sensor-events-20261219',True)
        prior=d.parent/'confirmation-20261219/build1/inputs.sha256'
        need(sha(prior.read_bytes())=='daf0c9b7ccb2d9be6c956f25c154c377e2d1d4e9d0f256b4b3d9dc8110e0bc2f','tools')
        existing={s.split('  ')[1] for s in prior.read_text().splitlines() if '  tools/' in s}
        parts={k:v for k,v in toolset.items() if k in existing or k.startswith(('tools/dbus-devel-','tools/glib2-devel-'))}
        need(len(parts)==13,'package count')
        parts['tools/'+headers.name]=headers
        build.names=['marble_vpn.so']
        ext,inner=build.scripts()
        inner=inner.replace('size=448m','size=312m').replace(' rm "$r/in.cpio"',' rm "$r/in.cpio"\n sleep 0.5')
        (out/'src.json').write_text(json.dumps(info,sort_keys=True,indent=2)+'\n')
        for k,v in data.items():
            f=out/k;f.parent.mkdir(exist_ok=True)
            f.write_bytes(v);parts['source/'+k]=f
        build.submit(build.transport(binding),out,parts,ext,inner,here/'compile.sh')
if __name__=='__main__':
    os.umask(0o077);d=Path(sys.argv[1]).resolve()
    if len(sys.argv)==2:print(json.dumps(inputs(d)[2],sort_keys=True,indent=2))
    elif len(sys.argv)==4:run(d,sys.argv[2],Path(sys.argv[3]))
    else:raise ValueError('DIR [buildN binding]')
