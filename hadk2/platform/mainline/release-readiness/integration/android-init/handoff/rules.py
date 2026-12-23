"""Resolve the small, named snapshot, never write or execute vendor commands."""
from pathlib import Path
import base64,collections,io,tarfile,sys,re
here=Path(__file__).resolve().parent
sys.path.insert(0,str(here.parent))
from plan import need,sha,old,BOOT,INIT,HALIUM,SELECT,DEDICATED,POST,IPA,START
from analyze import CATALOG
SOURCE='6311b538e53124a221e9e3ae541fe49c884c643bbb860c242395f5d70e7722d6'
HEALTH='vendor/etc/init/android.hardware.health@2.1-service.rc'
def snapshot(d):
    path=d/'init-policies-20261219-084840.log'
    raw=path.read_bytes()
    need(sha(raw)==SOURCE,'source capture')
    head,body=raw.decode().split('raw_start\n')
    body,tail=body.split('raw_end\n')
    need(tail=='end='+BOOT+'|init=1445\n' and head.startswith('boot='+BOOT+'|init=1445\n'),'boot identity')
    need(head.splitlines()[1:9]==['selector=ro.hardware|unknown','selector=ro.zygote|zygote64_32','selector=ro.build.version.sdk|32',
            'selector=ro.vndk.version|32','selector=ro.boot.init_rc|','inactive_import=system/system_ext/etc/init/init.vndk-32.rc',
            'inactive_import=system/system_ext/etc/init/init.vndk-nodef.rc','count=216'],'imports')
    cat=(d.parent/'android-init-20261219/init-catalog-20261219-082944.log').read_bytes()
    need(sha(cat)==CATALOG,'old capture')
    names=['init.environ.rc']+[x[11:] for x in cat.decode().splitlines() if x.startswith('unit_file=/')]
    pins={row[66:]:row[:64] for row in head.splitlines()[9:]}
    need(len(pins)==216 and set(names)==set(pins),'source names')
    results={}
    with tarfile.open(fileobj=io.BytesIO(base64.b64decode(''.join(body.split()),validate=True)),mode='r:') as arc:
        for f in arc:
            need(f.name in pins and f.name not in results and f.isfile() and f.size<=100000,f.name)
            raw=arc.extractfile(f).read()
            need(sha(raw)==pins[f.name] and b'\x00' not in raw and not f.name.startswith('/') and '..' not in f.name.split('/'),f.name)
            results[f.name]=raw
    need(results.keys()==pins.keys(),'file set')
    originals,_=old(d.parent/'android-init-20261219')
    for k,v in originals.items():
        if k!=POST:need(results[k]==v,k)
    need(sha(results[HEALTH])=='aa3631c26bbb5468694bc52928f0be2667ab0958629a7914bed9e8ec28dc0b3c','health declaration')
    return results
def sections(files):
    for path,data in files.items():
        header=[];first=0;lines=[]
        for index,line in enumerate(data.decode().splitlines(),1):
            text=line.strip()
            if not text or text.startswith('#'):continue
            words=text.split()
            if words[0] in ('import','service','on'):
                if header:yield path,first,header,lines
                first=index;header=words;lines=[]
            else:
                lines.append((index,words))
        if header:yield path,first,header,lines
if __name__=='__main__':
    contents=snapshot(Path(sys.argv[1]).resolve())
    print('files',len(contents),sum(len(v) for v in contents.values()))
    print(collections.Counter(h[0] for _,n,h,lines in sections(contents)))
