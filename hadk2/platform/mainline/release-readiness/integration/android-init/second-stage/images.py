#!/usr/bin/env python3
"""Check both independent FIT pairs and both USB payloads, without running a loader."""
import contextlib,sys,json,time
from pathlib import Path
src=Path(__file__).resolve().parent
sys.path.insert(0,str(src.parents[1]/'trial'))
from transport import (checked,need,OBSERVED,sha,cmdline,DT_ORIG,PROC_ORIG,
                       read_layout,read_fdt,member,NEW_BOOT,NEW_FIT,OUT,inspect,
                       capsule,FITFILE,BOOTFILE,mapped,ARGS,LOADER_DT)
SLOTS={b'androidboot.product.hardware.sku':b'marble',
       b'androidboot.product.vendor.sku':b'ukee',b'androidboot.hardware.sku':b'marble'}
USB9='b61277bbd0c535e6ca91a0fee4bf7b705fcd7afb22fc43e94326de8a9ea4dd6a'
FULL='bb4f81d63bcb71137b0df58f9fdab89c0d9c199fbe8a8125bd3f7c71f0ae9e50'
FULL_FIT='43ee4a2cf24a0b753ebf2ba7153ba74001924b2fee9183bbd608c3f55937f1c0'
def parse(raw,trial):
    need(raw.endswith(b'\0') and raw.count(b'\0')==1 and b'\n' not in raw,'argument terminator')
    tokens=raw[:-1].split()
    need(b'--' not in tokens and all(b'"' not in t and b"'" not in t for t in tokens),'argument quoting')
    for k,v in {**SLOTS,b'marble.hardware_policy':b'1' if trial else None}.items():
        need([t for t in tokens if t.partition(b'=')[0]==k]==([] if v is None else [k+b'='+v]),'missing, duplicated or invalid '+k.decode())
    need(not any(t.startswith((b'androidboot.init_rc=',b'androidboot.mode=charger')) for t in tokens),'unexpected alternative startup')
    return sha(raw)
def verify(d):
    p=d.parent/'paired-trial-20261219'
    e=d.parent/'empty-image-20261219'
    expected=cmdline(p)
    prior=expected.removesuffix(ARGS)
    need(sha(prior+b'\n')==PROC_ORIG and parse(prior+b'\0',False)==DT_ORIG,'original')
    digest=parse(expected+b'\0',True)
    need(digest=='8d4edc20c0a78cab851220cb146df0e1cb182abe03f7a7065ecabc2ab4948f0e','selected')
    records=[]
    def accept(k,args,fit,image):
        need(parse(args,True)==digest and args==expected+b'\0',k)
        records.append(dict(path=k,fit=fit,image=image,dt_bootargs=digest))
    for name in ('pair1','pair2'):
        with contextlib.ExitStack() as ctx:
            fit=mapped(ctx,p/name/FITFILE)
            outer=mapped(ctx,p/name/BOOTFILE)
            need(sha(fit)==NEW_FIT and sha(outer)==NEW_BOOT,'UFS payload identity')
            code,tree=capsule['decode'](outer)
            need(sha(tree)==LOADER_DT and member(code,b'bootargs')==expected,'launcher fields')
            board,_=inspect(code,fit,outer)
            accept(name,bytes(read_fdt(board)['/chosen/bootargs']),NEW_FIT,NEW_BOOT)
        time.sleep(.1)
    for root,dirname,image,fit_id in [(p,p/'pair1',USB9,NEW_FIT),*((e/n,e/n,FULL,FULL_FIT) for n in ('usb1','usb2'))]:
        with contextlib.ExitStack() as ctx:
            fit=mapped(ctx,dirname/FITFILE)
            outer=mapped(ctx,root/OUT)
            info,_=read_layout(outer,fit,fit_id)
            need(info['transport_sha']==image and info['bootarg_sha']==digest,'USB identity')
            board=bytes(read_fdt(fit)['/images/fdt/data'])
            accept('usb-pair' if root==p else root.name,bytes(read_fdt(board)['/chosen/bootargs']),fit_id,image)
        time.sleep(.1)
    tests=[]
    for k,v in {**SLOTS,b'marble.hardware_policy':b'1'}.items():
        tok=k+b'='+v
        tests.extend((expected.replace(tok,b''),expected.replace(tok,k+b'=absent'),expected+b' '+tok,expected+b' '+k))
    tests.extend((b'-- '+expected,expected+b'\0',expected+b' androidboot.mode=charger',expected+b' androidboot.init_rc=/other.rc'))
    for bad in tests:
        try:parse(bad+b'\0',True)
        except ValueError:continue
        raise ValueError('accepted invalid SKU or selector')
    return dict(original_boot=OBSERVED,sku={k.decode():v.decode() for k,v in SLOTS.items()},tested=records,
                restored_pair_cmdline=PROC_ORIG,rejected=len(tests),phone_execution=False,physical_boot_checked=False)
if __name__=='__main__':print(json.dumps(verify(Path(sys.argv[1]).resolve()),indent=2,sort_keys=True))
