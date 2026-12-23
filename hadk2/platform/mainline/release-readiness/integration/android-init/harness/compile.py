#!/usr/bin/env python3
"""Build the private ARM64 service test, using the existing paced isolated builder."""
import sys,os,fcntl,importlib.util,hashlib,re,base64,subprocess,shlex,gzip,xml.etree.ElementTree as ET
from pathlib import Path
here=Path(__file__).resolve().parent
def need(ok,reason):
    if not ok:raise ValueError(reason)
def sha(b):return hashlib.sha256(b).hexdigest()
def checked(path,pin):
    blob=path.read_bytes()
    need(sha(blob)==pin and not path.is_symlink(),path)
    return blob
def tool():
    path=here.parents[2]/'als/events/build.py'
    checked(path,'0bd54366aa8d73c24ac0370e67fd4739ba67f343392ff4f7c5e26f2ccdff0545')
    sys.path.insert(0,str(path.parent))
    spec=importlib.util.spec_from_file_location('limited',path)
    mod=importlib.util.module_from_spec(spec);spec.loader.exec_module(mod)
    return mod
def static_input(d):
    b=checked(d.parent/'signatures-20261219/jolla.primary.xml.gz','a68bdeef9400b429886e734227930b0de676c7d48490a01848490858ed703214')
    items=[e for e in ET.fromstring(gzip.decompress(b)) if e[0].text=='glibc-static']
    need(len(items)==1,'single vendor package')
    item=items[0]
    rel=item.find('{*}location').attrib['href']
    h=item.find('{*}checksum')
    n=int(item.find('{*}size').attrib['package'])
    need(rel=='oss/aarch64/glibc-static-2.41+git6-1.12.1.jolla.aarch64.rpm' and h.attrib['type']=='sha256' and n==1410016,'static library identity')
    path=d/Path(rel).name
    need(len(checked(path,h.text))==n,'size')
    return path,h.text
def setup(d):
    m=tool();m.names=['dispatch']
    ext,inner=m.scripts()
    need(ext.count('-lt 400000')==1,'output limit')
    ext=ext.replace('-lt 400000','-lt 960000')
    inner=inner.replace('size=448m','size=288m').replace(' rm "$r/in.cpio"',' rm "$r/in.cpio"\n sleep 0.5')
    table=checked(d.parent/'confirmation-20261219/build1/inputs.sha256','daf0c9b7ccb2d9be6c956f25c154c377e2d1d4e9d0f256b4b3d9dc8110e0bc2f').decode()
    parts={}
    for ln in table.splitlines():
        h,name=ln.split()
        if name.startswith('tools/'):parts[name]=(d.parent/'usb-supply-20261219'/name,h)
    need(len(parts)==11,'minimal compiler set')
    static,pin=static_input(d.parent/'early-log-20261219')
    parts['tools/'+static.name]=(static,pin)
    for k in ('dispatch.c',):parts['source/'+k]=(here/k,sha((here/k).read_bytes()))
    return m,ext,inner,parts
if __name__=='__main__':
    os.umask(0o077)
    need(len(sys.argv)==5 and sys.argv[1]=='--build-private' and re.fullmatch('build[0-9]+',sys.argv[3]),'--build-private DIR buildN binding')
    d=Path(sys.argv[2]).resolve()
    need(os.getuid()!=0 and d.name=='init-runtime-20261219','workspace')
    m,ext,inner,items=setup(d)
    with Path(m.__file__).open('rb') as lock:
        fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        for f,pin in items.values():need(m.digest(f)==pin and not f.is_symlink(),f)
        target=d/sys.argv[3];target.mkdir()
        for k,text in [('inside.sh',inner),('compile.sh',(here/'compile.sh').read_text())]:
            (target/k).write_text(text)
            items[k]=(target/k,sha(text.encode()))
        manifest=''.join(pin+'  '+k+'\n' for k,(_,pin) in sorted(items.items())).encode()
        (target/'inputs.sha256').write_bytes(manifest)
        cmd=ext.replace('MANIFEST_PIN',sha(manifest))
        (target/'invoke.sh').write_text(cmd)
        for file in ('inside.sh','compile.sh','invoke.sh'):
            subprocess.run(['sh','-n',target/file],timeout=4,check=True)
        parts={k:f for k,(f,h) in items.items()}
        parts['inputs.sha256']=target/'inputs.sha256'
        ssh=m.transport(Path(sys.argv[4]))+[shlex.join(['sh','-c',cmd])]
        proc=m.send_paced(ssh,parts,target)
        output=proc.stdout.decode(errors='replace')
        matches=re.findall(r'^output_begin=dispatch\n([a-zA-Z0-9+/=\n]+?)^output_end=dispatch\n',output,re.M)
        report=re.sub(r'^output_begin=dispatch\n[a-zA-Z0-9+/=\n]+?^output_end=dispatch\n','returned=dispatch\n',output,flags=re.M)
        need('output_begin' not in report,'truncated file')
        report+=proc.stderr.decode(errors='replace')+'exit='+str(proc.returncode)+'\n'
        (target/'build.log').write_text(report)
        print(report)
        need(proc.returncode==0 and 'private_build_cleaned=yes|rc=0' in report and len(matches)==1,'phone build')
        binary=base64.b64decode(''.join(matches[0].split()),validate=True)
        need(0<len(binary)<960000 and report.splitlines().count(sha(binary)+'  dispatch')==2,'output digest')
        (target/'dispatch').write_bytes(binary)
