#!/usr/bin/env python3
"""Assemble a size-limited, self-contained gallery trial in the approved phone wrapper."""
from pathlib import Path
import gzip,base64,hashlib,struct,zlib,sys,os,re,subprocess
here=Path(__file__).resolve().parent
def need(x,msg):
    if not x:raise ValueError(str(msg))
def sha(b):return hashlib.sha256(b).hexdigest()
def png(w,h,flip):
    def chunk(k,b):return struct.pack('>I',len(b))+k+b+struct.pack('>I',zlib.crc32(k+b))
    lines=[]
    for y in range(h):
        b=bytearray([0])
        for x in range(w):
            b.extend(((244,148,32),(37,88,183),(30,180,98),(230,70,145))[(int(x>=w//2)+2*int(y>=h//2)+flip)%4])
        lines.append(b)
    return (b'\x89PNG\r\n\x1a\n'+chunk(b'IHDR',struct.pack('>IIBBBBB',w,h,8,2,0,0,0))
            +chunk(b'IDAT',zlib.compress(b''.join(lines),6))+chunk(b'IEND',b''))
LIB='libnemothumbnailer-qt5.so.1'
CANDIDATE='50413cf803dbe6a7f8f56f102950f619b494f1f5460f76ed97bbf43ad376e1e6'
RPM='adaptation-marble-gallery-preview-1.0.12-1.aarch64.rpm'
PKG_PIN='200c2e3466b5465a4b38333cb800f396088214bfbbc7cf6978e983dfaed8873e'
HEADER_PIN='30bbb9bf3dcc9d8758f38e3074d91b2837e42490'
def build(stage,variant='stock',source=None):
    parts={name:(here/name).read_bytes() for name in ('private.sh','job.sh')}
    parts.update({'pictures/a.png':png(320,192,0),'pictures/b.png':png(192,320,1),'pictures/c.png':png(96,72,2)})
    scene=stage.parent/'qmlscene'
    raw=scene.read_bytes()
    need(not scene.is_symlink() and sha(raw)=='870b160a858bb0b7492ee5a65af999cd135197e7a099c1d981ee321265ba3112','runner')
    parts['pictures/scene.gz']=gzip.compress(raw,compresslevel=6,mtime=0)
    parts['pictures/models.qml']=(here/'models.qml').read_bytes()
    need(variant in ('stock','candidate'),'variant')
    parts['pictures/variant']=(variant+'\n').encode()
    if variant=='candidate':
        need(source is not None,'RPM')
        b=source.read_bytes()
        need(source.name==RPM and not source.is_symlink() and sha(b)==PKG_PIN,'unexpected RPM')
        parts['gallery.rpm']=b
        parts['pictures/library.sha256']=(CANDIDATE+'  '+LIB+'\n').encode()
    for name,b in parts.items():
        if name.endswith('.sh'):subprocess.run(['sh','-n'],input=b,check=True,timeout=3)
    for name,b in parts.items():
        p=stage/name;p.parent.mkdir(exist_ok=True);p.write_bytes(b)
    parts['local.sha256']=''.join(f'{sha(b)}  {name}\n' for name,b in sorted(parts.items())).encode()
    (stage/'local.sha256').write_bytes(parts['local.sha256'])
    steps=[]
    for name,b in sorted(parts.items()):
        steps.append("base64 -d >"+name+" <<'DATA'\n"+base64.encodebytes(b).decode()+'DATA')
    template=(here/'envelope.sh').read_text()
    transaction=(here/'staging.sh').read_text().replace('HEADER_PIN',HEADER_PIN).replace('PKG_PIN',PKG_PIN).replace('LIB_PIN',CANDIDATE)
    template=template.replace('# PRIVATE RPM',transaction+'\n'+'unpack' if variant=='candidate' else ':')
    template=template.replace('# UNDO RPM','undo' if variant=='candidate' else ':')
    need(template.count('# ATTACH')==1,'template')
    body=template.replace('# ATTACH','\n'.join(steps))
    need(len(body)<110000,'shell size')
    subprocess.run(['sh','-n'],text=True,input=body,check=True)
    path=stage/'suite.sh';path.write_text(body)
    return path
if __name__=='__main__':
    os.umask(0o077)
    d=Path(sys.argv[2]).resolve()
    need(d.name=='gallery-20261219' and os.getuid()!=0 and re.fullmatch('run[0-9]+',sys.argv[3]),'workspace')
    stage=d/sys.argv[3];stage.mkdir()
    candidate=len(sys.argv)==6
    if candidate:
        need(re.fullmatch('pack[1-9][0-9]*',sys.argv[5]),'input dir')
    script=build(stage,'candidate' if candidate else 'stock',d/sys.argv[5]/RPM if candidate else None)
    if sys.argv[1]=='--build':sys.exit()
    need(sys.argv[1]=='--isolated' and len(sys.argv) in (5,6),'--isolated OUT runN /path/to/phone.py')
    wrapper=Path(sys.argv[4]).resolve()
    need(wrapper==d.parent/'wave11i-ui-audio-ozwpswhz/phone.py','binding')
    tag='gallery-'+stage.name+'-'+sha(script.read_bytes())[:12]+'.log'
    log=wrapper.parent/tag
    need(not log.exists(),'log already exists')
    status=subprocess.run([sys.executable,'-B',wrapper,script,'--log',tag,'--seconds','98','--quiet'],timeout=108)
    blob=log.read_bytes()
    (stage/'run.log').write_bytes(blob)
    print('\n'.join(x for x in blob.decode(errors='replace').splitlines() if re.match(r'^(begin=|end=|cleanup=|phase=|variant=|library=|output=|orphan_probe=|post_remove|after_missing|model_exit|not_seen|.*[Ee]rror|/: .*uint32 5,)',x)))
    print('sha256='+sha(blob))
    sys.exit(status.returncode)
