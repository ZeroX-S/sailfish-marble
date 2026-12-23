#!/usr/bin/env python3
"""Build and independently read back the RAM stage including account defaults.
No boot tools or transport; only local data files, one stream at a time.
"""
from pathlib import Path
import json,sys,tempfile,os,re,time,contextlib,gzip
from first10 import SOURCE,need,checked,sha,volatile,PROGRAM,START
U=volatile.U
F=volatile.F
BASE_FIT='dcf90dae37228b78e0b55b69dbc811db17836a76185b8fc95e0b6f5172b61403'
BASE_USB='b91899f1e0aee6b8ec95ab788661dfcf31bf8950aba2ec885d9867c9becd52fb'
BASE_RD='c1149be0e27ac392bcf4a790293afbe5c0c944f20169051146f6d26da888b64b'
INIT='1ea62712e1581b5462fb514a8efd0653f7ce8ca0d7a7e1e957bfb489cd8e4561'
META='43b00fdc527188da5bee6f19ff1681b5d189fc08d2108ab35400872e52c5425f'
def validate(d):
    need(d.name=='halium-loops-20261219' and os.getuid()!=0 and d.stat().st_mode&0o077==0,'directory')
    r=json.loads(checked(d/'first10.json',META))
    f={k:checked(d/'first10'/k,h) for k,h in r['files'].items()}
    init=f['storage-init']
    need(sha(init)==INIT and init.count(f['publish'])==1 and init.count(f['early'])==1 and
         init.count(f['start-hwc2-session.sh'])==1 and sha(f['start-hwc2-session.sh'])==START,'first stage content')
    need(init.index(b'trial_args && trial_files /sysroot')<init.index(b'marble_publish_trial || rescue trial-compat')<
        init.index(f['early'])<init.index(b'bb touch /run/marble-hardware')<init.index(b'switch_root /sysroot'),'profile order')
    need((d/'storage10/selected').read_bytes().strip() in init and b'/etc/marble-trial9' not in init,'profile token')
    return init
def build(d,label):
    need(label in ('ram1','ram2') and not os.path.lexists(d/label),'output path')
    prev=d/('usb'+label[-1])
    init=validate(d)
    with tempfile.TemporaryDirectory(dir=d,prefix='.first-') as tmp:
        out=Path(tmp)/'result';out.mkdir()
        answer=volatile.usb['image'](prev/F,prev/U,out,(BASE_FIT,BASE_USB),BASE_RD,SOURCE,init)
        need(answer['remaining_fit_padding']>0 and answer['init']==INIT,'room')
        (out/'record.json').write_text(json.dumps(answer,indent=2,sort_keys=True)+'\n')
        out.rename(d/label)
    return answer
def verify(d,duplicate=None):
    init=validate(d)
    a,b=d/'ram1',d/'ram2'
    if duplicate is not None:b=duplicate
    report=json.loads((a/'record.json').read_text())
    need(report==json.loads((b/'record.json').read_text()),'matching records')
    pair=volatile.same(a/F,b/F),volatile.same(a/U,b/U)
    need(pair==(report['transport']['fit_sha'],report['transport']['transport_sha']),'pair')
    api=volatile.usb
    with contextlib.ExitStack() as ctx:
        fit=api['mapped'](ctx,a/F);pack=api['mapped'](ctx,a/U)
        actual,_=api['read_layout'](pack,fit,pair[0])
        need(report['transport']==actual,'transport')
        fields=api['read_fdt'](fit)
        tree=api['read_fdt'](bytes(fields['/images/fdt/data']))
        need(sha(tree['/chosen/bootargs'])=='8d4edc20c0a78cab851220cb146df0e1cb182abe03f7a7065ecabc2ab4948f0e','cmdline')
        blob=bytes(fields['/images/ramdisk/data'])
        need(sha(blob)==report['ramdisk'],'ramdisk digest')
        cpio=api['cpio'](gzip.decompress(blob))
        need(cpio['init'][1]==init and 'recovery' in cpio and len(cpio)==162 and sum(p.endswith('.ko') for p in cpio)==19,'contents')
        del fields,blob,cpio,tree
    with tempfile.TemporaryDirectory(dir=d,prefix='.old-') as tmp:
        out=Path(tmp)
        prior=checked(d/'storage10/storage-init',SOURCE)
        back=api['image'](a/F,a/U,out,pair,report['ramdisk'],INIT,prior)
        need(volatile.same(out/F,d/'usb1'/F)==BASE_FIT and volatile.same(out/U,d/'usb1'/U)==BASE_USB,'restored bytes')
        need(back==json.loads((d/'usb1/record.json').read_text()),'predecessor')
    return dict(first_start=report,storage_only=back,trial_boot=False,exact_reverse=True,builds=2,
                physical_rollback=False,system_modified=False,signed=False,delivery_accepted=False)
if __name__=='__main__':
    os.umask(0o077)
    d=Path(sys.argv[1]).resolve()
    if len(sys.argv)==4 and sys.argv[2]=='--make':rec=build(d,sys.argv[3])
    elif sys.argv[2:]==['--verify']:rec=verify(d)
    else:raise ValueError('--make ram1 or ram2, --verify')
    print(json.dumps(rec,sort_keys=True,indent=2))
