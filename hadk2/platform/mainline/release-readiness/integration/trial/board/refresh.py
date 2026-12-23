#!/usr/bin/env python3
"""Update only the model in the v10 RAM board tree. Local files, no device operations."""
from pathlib import Path
import contextlib, gzip, hashlib, json, os, re, runpy, stat, struct, subprocess, sys, tempfile, time

HERE = Path(__file__).resolve().parent
MAIN = HERE.parents[3]
sys.path.insert(0, str(HERE.parent))
from transport import (FIRST, FITFILE, KERNEL, OUT, PAGE, SIZE, change_fit, checked, cmdline,
                       cpio, independent, mapped, need, origin, read_fdt, read_layout, sha, v4_header)
from material import work
from engine import capsule

api = runpy.run_path(str(MAIN/'build-fit-ram-boot.py'))
factory = runpy.run_path(str(MAIN/'adreno/board.py'))
SOURCE = '6e8bebc35ce1dfae945746449cbe99499ca0ddbf7963df52b358d2c66ffb9bd9'
TRANSPORT = '36ab2ff9f73a4c3c014aad1d9e6f0556a08c9d31e6da2e88c5889330e61262dc'
IMAGE = '5a6c14eb70697d5e1483cdae6019ab031ef87d9ce1cf4637161006105478fde0'
BOARD = '3c087d33e29b55c3d968142eab26293c4ee1e1b7fcc3e0d7222eb8bdfff91ca0'
UPDATED = '0bf33392bb22aab8055e0fa187c049ee21487ac99e1022a81ea2a95cfb7cb5bd'
RAM = '83a8c4ffb7f6f540cf297b7b8364c63bfab8e75ed1a43e6fa6acd4ba4be071b6'
INIT = '1ea62712e1581b5462fb514a8efd0653f7ce8ca0d7a7e1e957bfb489cd8e4561'
TARGET = '/soc@0/gpu@3d00000'
FIELD = 'qcom,gpu-model'
KEY = TARGET+'/'+FIELD
MODEL = 'Adreno725v1'
FDT = '/images/fdt/data'
HASH = '/images/fdt/hash-1/value'
RD = '/images/ramdisk/data'
ZIMAGE = '/images/kernel/data'
ARGS = '8d4edc20c0a78cab851220cb146df0e1cb182abe03f7a7065ecabc2ab4948f0e'
def encode(obj):
    return (json.dumps(obj, sort_keys=True, indent=2)+'\n').encode()
def roots(out):
    need(out.name=='hadk2-fit-refresh-20261220' and out.is_dir() and out.resolve()==out and
         out.stat().st_uid==os.getuid()!=0 and out.stat().st_mode&0o077==0,'private offline output')
    pair=out.parent/'paired-trial-20261219'
    w=work(pair)
    return w/'halium-loops-20261219', w/'kernel-power-20261219', pair
def regular(path):
    st=path.lstat()
    need(stat.S_ISREG(st.st_mode) and st.st_nlink==1 and st.st_uid==os.getuid() and
         path.resolve()==path and st.st_mode&0o077==0,'private file '+str(path))
def board_delta(old, new):
    before=read_fdt(old)
    after=read_fdt(new)
    need(len(before)==4570 and KEY not in before and after.keys()==before.keys()|{KEY},'unexpected DT keys')
    need(after[KEY]==MODEL.encode()+b'\0' and all(after[k]==v for k,v in before.items()),'unexpected DT values')
    need(sha(old)==BOARD and sha(new)==UPDATED,'board bytes')
    api['verify_kgsl_device_tree'](new,require_model=True)
    api['verify_panel_0b_device_tree'](new)
    api['verify_rtc_read_at_boot'](new)
    need(after['/soc@0/geniqup@9c0000/spi@990000/touchscreen@0/interrupts']==struct.pack('>II',21,2),'touch IRQ')
    need(sha(after['/chosen/bootargs'])==ARGS,'arguments')
    for key in ('/marble-bluetooth-power','/goodix-fingerprint','/soc@0/geniqup@ac0000/i2c@a84000/nfc@28',
                '/soc@0/cci@ac15000/i2c-bus@0/camera@10','/soc@0/cci@ac15000/i2c-bus@0/camera@1a',
                '/soc@0/cci@ac15000/i2c-bus@1/camera@10'):
        need(after[key+'/compatible'],'missing board device '+key)
    therm=[k for k in after if '/adc@3100/channel@' in k and k.endswith('/label') and bytes(after[k]).endswith(b'_therm\0')]
    need(len(therm)==8,'ADC thermistors')
    return len(before)
def undo_tree(data):
    """Invert only the added FDT_PROP and appended property name. No base tree as input."""
    need(sha(data)==UPDATED,'wrong reverse input')
    h=list(struct.unpack_from('>10I',data))
    key=FIELD.encode()+b'\0'
    value=MODEL.encode()+b'\0'
    need(h[2]+h[9]==h[3] and h[3]+h[8]==len(data)==h[1] and data.endswith(key),'strings')
    prop=struct.pack('>III',3,len(value),h[8]-len(key))+value
    need(len(prop)%4==0 and data.count(prop)==1,'property encoding')
    offset=data.index(prop)
    need(h[2]<=offset<h[3]-len(prop) and data[offset-12:offset]==b'gpu@3d00000\0','node')
    h[1]-=len(prop)+len(key)
    h[3]-=len(prop)
    h[8]-=len(key)
    h[9]-=len(prop)
    tree=struct.pack('>10I',*h)+data[40:offset]+data[offset+len(prop):-len(key)]
    need(sha(tree)==BOARD,'board inverse')
    return tree
def new_tree(data, scratch):
    need(sha(data)==BOARD and KEY not in read_fdt(data),'input must be the complete v10 tree')
    p=scratch/'board.dtb'
    with p.open('xb') as fp: fp.write(data)
    subprocess.run(['fdtput','-t','s',p,TARGET,FIELD,MODEL],timeout=4,check=True)
    need(subprocess.check_output(['fdtget','-t','s',p,TARGET,FIELD],timeout=4)==b'Adreno725v1\n','libfdt model')
    changed=p.read_bytes()
    board_delta(data,changed)
    need(undo_tree(changed)==data,'non-reversible edit')
    return changed
def check_inner(fit, system, kernel):
    top=read_fdt(fit)
    need(top['/images/kernel/description']==b'Marble 7.2.8-marble-hadk2\0','release')
    need(sha(top[ZIMAGE])==KERNEL and sha(top[RD])==RAM,'kernel and ramdisk binding')
    with (kernel/'release-tree/metadata/Image').open('rb') as orig:
        need(hashlib.file_digest(orig,'sha256').hexdigest()==IMAGE,'source image')
    need(sha(gzip.decompress(top[ZIMAGE]))==IMAGE,'kernel input')
    ents=cpio(gzip.decompress(top[RD]))
    need(len(ents)==162 and ents['init'][1]==checked(system/'first10/storage-init',INIT) and
         ents['init'][2]==0o100755 and ents['recovery'][2]==0o100755,'init and recovery')
    early=json.loads(checked(kernel/'early-rebuilt.json','a9724a2a4b9583dd0fd0d375f0015cbc253e3c3521c160855985defaad3a271e'))
    mods={k:sha(v[1]) for k,v in ents.items() if k.endswith('.ko')}
    need(len(mods)==19 and mods==early['new_modules'] and
         ents['android/marble-initrd/modules.load'][1].decode().splitlines()==early['ordered'],'early modules')
    cov=json.loads((kernel/'release-tree/coverage.json').read_text())
    need(cov['release']=='7.2.8-marble-hadk2','ABI')
    for k,pin in mods.items():
        v=cov['by_name'][Path(k).stem.replace('-','_')]
        need(pin==v['sha256']==sha(checked(kernel/'release-tree/lib/modules'/cov['release']/v['path'],pin)) and
             capsule['api']['elf_versions'](ents[k][1]),k)
    return dict(abi=cov['release'],image=IMAGE,compressed_kernel=KERNEL,ramdisk=RAM,init=INIT,
                early_modules=len(mods),cpio_records=len(ents)-1,recovery=sha(ents['recovery'][1]))
def wrap(src, dest, reverse):
    files=read_fdt(src)
    tree=bytes(files[FDT])
    if reverse:
        board=undo_tree(tree)
    else:
        with tempfile.TemporaryDirectory(dir=dest) as scratch:
            board=new_tree(tree,Path(scratch))
    room=change_fit(src,dest/FITFILE,board,bytes(files[RD]))
    with (dest/FITFILE).open('rb') as f,(dest/OUT).open('xb') as target:
        target.write(v4_header(len(src)))
        while chunk:=f.read(1048576):
            target.write(chunk)
            time.sleep(.02)
        need(target.tell()<=SIZE,'size')
        target.write(bytes(SIZE-target.tell()))
    return room
def compare(base,dest,abi,reference,*,system=None):
    with contextlib.ExitStack() as ctx:
        for directory in (base,dest):
            for k in (FITFILE,OUT):regular(directory/k)
        old=mapped(ctx,base/FITFILE)
        v4=mapped(ctx,base/OUT)
        new=mapped(ctx,dest/FITFILE)
        usb=mapped(ctx,dest/OUT)
        prev,layout=read_layout(v4,old,SOURCE)
        need(prev['transport_sha']==TRANSPORT,'source transport')
        now,protected=read_layout(usb,new,sha(new))
        need(prev==reference and layout==protected and len(protected)==118,'protected memory')
        need(now=={**prev,'fit_sha':sha(new),'transport_sha':sha(usb)},'transport layout')
        top=read_fdt(old)
        revised=read_fdt(new)
        delta=sorted(k for k in top if top[k]!=revised.get(k))
        need(top.keys()==revised.keys() and delta==[FDT,HASH],'scope')
        count=board_delta(bytes(top[FDT]),bytes(revised[FDT]))
        del top,revised
        contents=check_inner(new,system if system is not None else base.parent,abi)
        with tempfile.TemporaryDirectory(dir=dest,prefix='.undo-') as tmp:
            path=Path(tmp)
            need(wrap(new,path,True)==247884,'restored space')
            for name,pin in [(FITFILE,SOURCE),(OUT,TRANSPORT)]:
                with (path/name).open('rb') as f,(base/name).open('rb') as original:
                    need(hashlib.file_digest(f,'sha256').hexdigest()==pin,'inverse '+name)
                    f.seek(0)
                    while x:=original.read(1048576):
                        need(x==f.read(len(x)),'different bytes')
                    need(not f.read(1),'long inverse')
        h=struct.unpack_from('>10I',new)
        return dict(source=SOURCE,source_transport=TRANSPORT,transport=now,usb_bytes=len(usb),
                    inner=contents,fit_fields_changed=delta,preserved_properties=count,
                    old_dtb=BOARD,board=UPDATED,added={KEY:MODEL},fit_padding=len(new)-h[3]-h[8],
                    first_stage=FIRST,exact_reverse=True,physical_boot=False,production_install=False,
                    kernel_ahb_fix_proven=False,signed=False,release_accepted=False)
def build(out,label):
    system,abi,_=roots(out)
    need(label in ('pair1','pair2') and not os.path.lexists(out/label),'fresh private pair')
    prior=system/('ram'+label[-1])
    rec=json.loads(checked(prior/'record.json','6a5a55ea670561095babb999654476ae69a9ea8834d58ff995c596a5ba989136'))
    with tempfile.TemporaryDirectory(dir=out,prefix='.edit-') as tmp:
        dest=Path(tmp)/'result'
        dest.mkdir()
        with contextlib.ExitStack() as ctx:
            old=mapped(ctx,prior/FITFILE)
            need(sha(old)==SOURCE,'base FIT')
            free=wrap(old,dest,False)
        answer=compare(prior,dest,abi,rec['transport'])
        need(free==answer['fit_padding']==247848,'protected capacity')
        (dest/'record.json').write_bytes(encode(answer))
        dest.rename(out/label)
    return answer
if __name__=='__main__':
    os.umask(0o077)
    need(len(sys.argv)==3,'WORK pair1|pair2')
    print(encode(build(Path(sys.argv[1]).resolve(),sys.argv[2])).decode(),end='')
