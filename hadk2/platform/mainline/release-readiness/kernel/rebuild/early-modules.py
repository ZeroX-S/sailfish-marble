"""Inspect only the module entries and DT in the pinned active FIT.
Can also verify an in-memory replacement of those entries against a new
CRC-checked tree. Nothing is written into an image or the handset.
"""
import argparse,gzip,hashlib,json,struct,stat,runpy,re
from pathlib import Path

def require(ok,detail):
    if not ok:raise ValueError(detail)
def sha(content):return hashlib.sha256(content).hexdigest()
def elf_versions(blob):
    require(blob[:6]==b'\x7fELF\x02\x01' and struct.unpack_from('<H',blob,18)[0]==183,'AArch64 ELF expected')
    pos,=struct.unpack_from('<Q',blob,40)
    size,num,index=struct.unpack_from('<HHH',blob,58)
    require(size==64 and 0<index<num and pos+size*num<=len(blob),'section table bounds')
    def header(n):return struct.unpack_from('<IIQQQQIIQQ',blob,pos+size*n)
    h=header(index)
    names=blob[h[4]:h[4]+h[5]]
    for n in range(num):
        h=header(n)
        if names[h[0]:].partition(b'\0')[0]==b'__versions':
            require(h[4]+h[5]<=len(blob),'version section bounds')
            return h[5]>0 and b'module_layout\0' in blob[h[4]:h[4]+h[5]]
    return False
def entries(data):
    cursor=0
    while True:
        start=cursor
        require(data[cursor:cursor+6]==b'070701','not newc')
        fields=[int(data[cursor+6+8*i:cursor+14+8*i],16) for i in range(13)]
        namesz=fields[11]
        require(1<=namesz<=8192,'bad name size')
        end=cursor+110+namesz
        require(data[end-1]==0,'missing NUL')
        name=data[cursor+110:end-1].decode()
        bstart=(end+3)&~3
        bend=bstart+fields[6]
        cursor=(bend+3)&~3
        require(cursor<=len(data),'entry outside archive')
        if name=='TRAILER!!!':
            require(not any(data[cursor:]),'unexpected trailing bytes')
            yield name,data[start:],b'',0
            return
        require(not name.startswith('/') and '..' not in Path(name).parts,'invalid archive path')
        yield name,data[start:bstart],data[bstart:bend],fields[1]
def fit_inputs(file):
    fdt=runpy.run_path(str(Path(__file__).resolve().parents[3]/'build-fit-ram-boot.py'))['fit_properties']
    blob=file.read_bytes()
    require(sha(blob)=='c3d982e92b89ecf0c8698a6968dabe7977ec7807642043bf5881cccc58d9b9c7','not paired handset FIT')
    props=fdt(blob)
    components={}
    for item in ('ramdisk','kernel','fdt'):
        base='/images/'+item+'/'
        value=bytes(props[base+'data'])
        require(bytes(props[base+'hash-1/algo'])==b'sha256\0',item)
        require(hashlib.sha256(value).digest()==props[base+'hash-1/value'],item)
        components[item]=value
    require(sha(components['fdt'])=='4020527c50395b6f03120df3bf331bb311f8965fb6f3667fc55806cf8c0e0de6','physical DT')
    return gzip.decompress(components['ramdisk']),components['fdt'],fdt

def rebase(archive,paths):
    result=bytearray()
    for name,header,payload,mode in entries(archive):
        if name=='TRAILER!!!':
            result.extend(header[:(110+len(name)+1+3)&~3]);break
        if name in paths:
            require(stat.S_ISREG(mode) and payload[:4]==b'\x7fELF','module type')
            payload=paths[name]
            header=header[:54]+f'{len(payload):08X}'.encode()+header[62:]
        result.extend(header)
        result.extend(payload)
        result.extend(bytes(-len(payload)%4))
    result.extend(bytes(-len(result)%512))
    return bytes(result)
def main(args):
    data,physical,fdt=fit_inputs(args.fit)
    raw={name:(h,v,m) for name,h,v,m in entries(data)}
    listed=raw['android/marble-initrd/modules.load'][1].decode().splitlines()
    current={k:sha(v) for k,(h,v,m) in raw.items() if k.endswith('.ko')}
    require(len(listed)==len(current)==len(set(listed))==19 and all('android/marble-initrd/modules/'+k in current for k in listed),'early module list')
    require(len(raw)==sum(1 for _ in entries(data)),'duplicate archive entries')
    embedded=[]
    for key in current:
        payload=raw[key][1]
        tag=re.search(rb'\0vermagic=([^\x00]+)',payload)
        require(tag and tag[1].split()[0]==b'7.2.8',key)
    for k,(h,v,m) in raw.items():
        if stat.S_ISREG(m) and v.startswith(b'#!') and b'7.2.8' in v:embedded.append(k)
    out=dict(fit=sha(args.fit.read_bytes()),ramdisk=sha(data),early_modules=current,init_scripts_pinning_old_release=embedded,
             ordered=listed,non_module_entries=len(raw)-len(current)-1,device_tree=sha(physical),built=False)
    dt=fdt(physical)
    if args.adc:
        adc=fdt(args.adc.read_bytes())
        changed=[k for k,v in dt.items() if adc.get(k)!=v]
        extra=set(adc)-set(dt)
        require(not changed and len(extra)==12 and all(k.startswith('/soc@0/spmi@c400000/pmic@0/adc@3100/channel@') for k in extra),'unexpected DT change')
        out.update(previous_properties=len(dt),adc_additions=len(extra),adc_candidate=sha(args.adc.read_bytes()))
    if args.release:
        cov=json.loads((args.release/'coverage.json').read_text())
        require(cov['release']==args.kernel_release and cov['covered']==138,'requires verified release')
        updated={}
        for name in current:
            key=Path(name).stem.replace('-','_')
            meta=cov['by_name'][key]
            v=(args.release/'lib/modules'/cov['release']/meta['path']).read_bytes()
            require(sha(v)==meta['sha256'] and ('vermagic='+args.kernel_release+' ').encode() in v and elf_versions(v),key)
            updated[name]=v
        changed=rebase(data,updated)
        count=0
        for k,h,v,m in entries(changed):
            if k=='TRAILER!!!':continue
            a,b,t=raw[k]
            if k in current:
                require(v==updated[k] and a[:54]+a[62:]==h[:54]+h[62:] and m==t,k)
            else: require((a,b,t)==(h,v,m),'non-module content changed')
            count+=1
        require(count==len(raw)-1,'entry coverage')
        out.update(built=True,new_modules={k:sha(v) for k,v in updated.items()},other_entries_unchanged=True)
    out.update(image_generated=False,phone_changed=False)
    return out

if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('fit',type=Path)
    p.add_argument('--adc',type=Path);p.add_argument('--release',type=Path)
    p.add_argument('--kernel-release',choices=('7.2.8-marble-hadk1','7.2.8-marble-hadk2'),default='7.2.8-marble-hadk1')
    print(json.dumps(main(p.parse_args()),indent=2))
