"""Take only the selected early boot records and metadata edge cases from the verified trial."""
import os,sys,tarfile,base64,json,time,collections
from pathlib import Path, PurePosixPath
from compression import zstd
from receipt import scope,root,need,sha,NAME,encode
from combine import TOP,Fingerprint,title
from layout_data import TARGET
def select(d):
    info,entries=root(scope(d))
    cf=(d/'control10/manifest.json').read_bytes()
    layout=(d/'release10/trial-layout.json').read_bytes()
    need(sha(cf)=='3ecd3fa7e6ba72066ba097b1a288f981b19adb551970d9ec2f6bfefd39842392','guard')
    need(sha(layout)=='fe746ba9ac2433f74578e2b0dafef970966ebf2a7054c7beaf3d188cabef4e90','layout')
    spec=json.loads(cf);live=json.loads(layout)['profile']
    chosen=set(spec['root_files'])|set(spec['links'])|set(live['wants'])|set(live['mask'])
    need(len(spec['root_files'])==86 and len(spec['links'])==15 and len(chosen)==114,'coverage')
    chosen.update(['/bin/gawk','/bin/gawk-3.1.5','/usr/sbin/mms-engine','/var/log/journal','/etc/machine-id',
        TARGET+'/vendor/lib64/hw/android.hardware.health@2.0-impl-2.1-qti.so',
        TARGET+'/system/system/bin/run-as',TARGET+'/odm'])
    chosen.update(k for k in entries if k.startswith('/etc/oneshot.d/0/') and entries[k]['kind']=='l')
    for k in sorted(chosen):
        for parent in PurePosixPath(k).parents:
            name=str(parent);need(entries[name]['kind']=='d',name);chosen.add(name)
    return info,{p:entries[p] for p in sorted(chosen)}
class Paced(Fingerprint):
    def read(self,n):
        data=super().read(n)
        time.sleep(len(data)/16777216)
        return data
def capture(d):
    info,selected=select(d)
    payload={}
    want={title(k):k for k,v in selected.items() if v['kind']=='f'}
    need(sum(v['size'] for v in selected.values())<5*1024**2,'sample size')
    path=scope(d)/'root1'/NAME
    with path.open('rb') as fp:
        source=Paced(fp)
        with zstd.ZstdFile(source,'rb') as z,tarfile.open(fileobj=z,mode='r|',bufsize=262144,stream=True,
                                                          encoding='utf-8',errors='surrogateescape') as tar:
            for row in tar:
                if row.name not in want:continue
                p=want[row.name]
                item=selected[p]
                need(p not in payload and row.isfile() and row.size==item['size'],'file')
                with tar.extractfile(row) as f:raw=f.read()
                need(sha(raw)==item['digest'],p)
                payload[p]=base64.b64encode(raw).decode('ascii')
                if len(payload)%30==0:print('selected',len(payload),file=sys.stderr,flush=True)
            pad=z.read(10241);need(len(pad)<=10240 and not any(pad),'tar padding')
        need(not fp.read(1) and source.h.hexdigest()==info['sha256'] and payload.keys()==set(want.values()),'archive')
    data=zstd.compress(encode(payload),level=1)
    with (scope(d)/'selection.json.zst').open('xb') as out:out.write(data)
    return dict(archive=info['sha256'],sample=sha(data),sample_bytes=len(data),coverage=collections.Counter(v['kind'] for v in selected.values()),
                payload_bytes=sum(v['size'] for v in selected.values()),full_install=False,phone_access=False)
if __name__=='__main__':
    os.umask(0o077)
    print(encode(capture(Path(sys.argv[1]).resolve())).decode(),end='')
