"""Match an upstream tag to the ARM64 release build before compiling any code."""
import gzip,hashlib,json,os,re,subprocess,sys,tarfile,tempfile,time
import xml.etree.ElementTree as ET
from pathlib import Path
HERE=Path(__file__).resolve().parent
PARENT=HERE.parent
sys.path.insert(0,str(PARENT))
from tools import sha,need
from plugin import inputs
# The shared compiler also imports a directory with prepare.py and verify.py.
sys.path.remove(str(PARENT))
sys.path.insert(0,str(PARENT))
from dns import patched
TAG='c5da8352793aba73a6d8d25ee490e520ad98547c'
ARCHIVE='0da439fd29458c478bc6b7e753c04c02788ae257ebad40669627c2608e1383d4'
PACKAGES='''iptables libdbusaccess libdbuslogserver-common libdbuslogserver-dbus
libglibutil libgofono libgofonoext libgsupplicant libiphb libmce-glib libnl
systemd usb-moded'''.split()
def raw(f):
    need(f.resolve()==f and f.is_file() and f.stat().st_size<=4000000,f)
    return f.read_bytes()
def obtain(f,url,pin,size,fetch):
    if fetch and not os.path.lexists(f):
        with tempfile.TemporaryDirectory(dir=f.parent) as t:
            p=Path(t)/'payload'
            subprocess.run(['curl','--disable','--proto','=https','--proto-redir','=https','-fsSL',
                  '--retry','1','--max-time','32','--connect-timeout','6','--max-filesize',str(size),
                  '--limit-rate','500k',url,'-o',p],timeout=70,check=True)
            need(sha(raw(p))==pin,'invalid transfer '+f.name)
            p.rename(f)
            time.sleep(.4)
    need(sha(raw(f))==pin and f.stat().st_size<=size,'identity '+f.name)
def headers(d,fetch):
    need(d.name=='connmand-20261220' and not d.stat().st_mode&0o077 and os.getuid()!=0,'work area')
    dest=d/'headers'
    if fetch:dest.mkdir(exist_ok=True)
    need(dest.resolve()==dest and dest.is_dir(),'header cache')
    primary=(d.parent/'signatures-20261219/jolla.primary.xml.gz').read_bytes()
    need(sha(primary)=='a68bdeef9400b429886e734227930b0de676c7d48490a01848490858ed703214','release repository')
    entries={};incs=set()
    for row in ET.fromstring(gzip.decompress(primary)):
        if row[0].text not in {x+'-devel' for x in PACKAGES}:continue
        path=row.find('{*}location').get('href')
        f=dest/Path(path).name
        size=int(row.find('{*}size').get('package'))
        check=row.find('{*}checksum')
        need(path=='oss/aarch64/'+f.name and row[1].text=='aarch64' and 0<size<=150000 and check.get('type')=='sha256',f)
        obtain(f,'https://releases.jolla.com/releases/5.3.0.26/jolla/aarch64/'+path,check.text,size,fetch)
        need(f.stat().st_size==size and row[0].text not in entries,'package')
        entries[row[0].text]=f
        files=subprocess.check_output(['bsdtar','-tf',f],timeout=4,text=True).splitlines()
        for name in files:
            if re.fullmatch(r'[.]/usr/include/[a-z0-9_-]+/[^/]+[.]h',name):
                incs.add(str(Path(name[1:]).parent))
        if fetch:print('verified',f.name,flush=True,file=sys.stderr)
    need(len(entries)==len(PACKAGES),'headers')
    return {f.name:f for f in entries.values()},sorted(incs)
def base(d,fetch=False):
    f=d/'upstream.tar.gz'
    obtain(f,'https://codeload.github.com/sailfishos/connman/tar.gz/'+TAG,ARCHIVE,4000000,fetch)
    files={};data={}
    with tarfile.open(f,'r:gz') as tar:
        prefix='connman-'+TAG+'/connman/'
        for m in tar:
            if not m.name.startswith(prefix) or not m.isfile():continue
            k=m.name[len(prefix):]
            if k.endswith(('.c','.h','.h.in','.am','.plugins','.ver')) and k.split('/')[0] in (
                    'include','gweb','gdbus','gdhcp','src','vpn','plugins','Makefile.am','Makefile.plugins'):
                need(re.fullmatch('[a-zA-Z0-9_/.-]+',k) and '..' not in k and k not in files,k)
                files[k]=tar.extractfile(m).read()
    prev=d.parent/'tunnel-20261220'
    data0,dev,route=inputs(prev)
    before,after,changes=patched(prev)
    debug=next(prev.glob('connman-debugsource-*.rpm'))
    with tempfile.TemporaryDirectory(dir=d) as t:
        # Read only the already verified source RPM, never run a scriptlet.
        subprocess.run(['bsdtar','--no-same-owner','-xf',debug],cwd=t,check=True,timeout=6)
        src=Path(t)/'usr/src/debug/connman-1.40+git44-1.50.1.jolla.aarch64'
        builtin=(src/'src/builtin.h').read_bytes()
        plugins=re.findall(rb'^extern struct connman_plugin_desc __connman_builtin_(\w+);$',builtin,re.M)
        need(len(set(plugins))==len(plugins)==19 and b'vpn' in plugins,'plugins')
        core={str(p.relative_to(src)) for p in src.glob('src/*.c')}-{'src/connmand-wait-online.c'}
        shared={str(p.relative_to(src)) for g in ['gweb','gdbus','gdhcp','src/shared'] for p in (src/g).glob('*.c')}-{'src/shared/mnlg.c'}
        units=sorted(core|shared|{'vpn/vpn-settings.c','vpn/vpn-util.c','plugins/sailfish_signalpoll.c'}|
                    {'plugins/'+n.decode()+'.c' for n in plugins})
        for name in units:
            need(raw(src/name)==files[name],name)
            data[name]=files[name]
        for name,body in files.items():
            if not name.endswith('.h'):continue
            if name.startswith('include/'):data['include/connman/'+name[8:]]=body
            data[name]=body
        data['src/builtin.h']=builtin
    data['include/connman/version.h']=files['include/version.h.in'].replace(b'@VERSION@',b'1.40+git44')
    need(data['include/connman/version.h']==subprocess.check_output(['bsdtar','-xOf',dev,'*/version.h']),'version.h')
    data['src/connman.ver']=files['src/connman.ver']
    need(sha(data['plugins/vpn.c'])==route['original'] and data['src/dns-systemd-resolved.c']==before.encode(),'original units')
    data['plugins/vpn.c']=data0['vpn.c'].replace(b'CONNMAN_PLUGIN_DEFINE(marble_vpn,',b'CONNMAN_PLUGIN_DEFINE(vpn,')
    need(sha(data['plugins/vpn.c'])==route['fixed'],'built-in route source')
    data['src/dns-systemd-resolved.c']=after.encode()
    data['units']=('\n'.join(units)+'\n').encode()
    return data,dict(commit=TAG,tar=ARCHIVE,matched_release_units=len(units),debugsource=sha(raw(debug)),
        builtin=sha(builtin),plugins=[x.decode() for x in plugins],route=route['patch'],dns=changes,
        inputs={n:sha(data[n]) for n in units})
def materials(d,fetch=False):
    pkgs,incs=headers(d,fetch)
    sources,rec=base(d,fetch)
    rec['headers']={k:sha(raw(f)) for k,f in sorted(pkgs.items())}
    rec['includes']=incs
    return pkgs,sources,rec
if __name__=='__main__':
    os.umask(0o077)
    need(sys.argv[2:] in ([],['--fetch']),'arguments')
    print(json.dumps(materials(Path(sys.argv[1]).resolve(),len(sys.argv)==3)[2],sort_keys=True,indent=2))
