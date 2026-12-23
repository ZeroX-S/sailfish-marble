"""Package just the new RAM-only init. Do not run or contact an actual loader."""
from first_profile import *
from engine import FITFILE,KERNEL
from transport import OUT,SIZE,origin,read_layout,mapped,cpio,gzip
import runpy,contextlib,tempfile,time
OLD=('43ee4a2cf24a0b753ebf2ba7153ba74001924b2fee9183bbd608c3f55937f1c0',
     'bb4f81d63bcb71137b0df58f9fdab89c0d9c199fbe8a8125bd3f7c71f0ae9e50')
OLD_RD='b8f56928e5f47392477d1649ff56393c642b6897a29f0f29f08b6677aeed0949'
def api():
    f=ASSEMBLY/'usb-image.py'
    checked(f,'fc03c185913b6b3cb7ef08a6c12a94363cbd60160f89e868419f4deb39870ee3')
    return runpy.run_path(str(f))['image']
def create(d,name):
    base=source(d)
    need(re.fullmatch('ram[0-9]+',name) and not os.path.lexists(d/name),'fresh output')
    material,plan=profile(d)
    need(plan==json.loads((d/'candidate.json').read_bytes()),'profile proof')
    old=base/'usb1'
    origin(base.parent/'paired-trial-20261219')
    with tempfile.TemporaryDirectory(prefix='.offline-',dir=d) as tmp:
        out=Path(tmp)/'out';out.mkdir()
        result=api()(old/FITFILE,old/OUT,out,OLD,OLD_RD,OLD_INIT,material['init'])
        need(result['remaining_fit_padding']>0 and result['init']==plan['sha256']['init'],'new init')
        (out/'result.json').write_text(json.dumps(result,indent=2,sort_keys=True)+'\n')
        out.rename(d/name)
    return result
def exact(a,b):
    need(a.is_file() and b.is_file() and not a.is_symlink() and not b.is_symlink(),'files')
    with a.open('rb') as x,b.open('rb') as y:
        while True:
            buf=x.read(1048576)
            need(buf==y.read(1048576),'byte comparison')
            if not buf:break
            time.sleep(.029)
def verify(d,reverse=False):
    base=source(d)
    material,plan=profile(d)
    a=d/'ram1';b=d/'ram2'
    result=json.loads((a/'result.json').read_text())
    for k in [FITFILE,OUT,'result.json']:exact(a/k,b/k)
    wrap=result['transport'];pair=(wrap['fit_sha'],wrap['transport_sha'])
    need(pair[0]!=OLD[0] and pair[1]!=OLD[1] and wrap['fit_bytes']==33557032,'dedicated transport')
    with contextlib.ExitStack() as stack:
        f=mapped(stack,a/FITFILE);img=mapped(stack,a/OUT)
        need(sha(f)==pair[0] and sha(img)==pair[1] and len(img)==SIZE,'offline stage')
        view,_=read_layout(img,f,pair[0])
        need(view==wrap,'USB layout')
        before=mapped(stack,base/'usb1'/FITFILE)
        need(sha(before)==OLD[0],'old board')
        old=read_fdt(before);now=read_fdt(f)
        need(old.keys()==now.keys() and sorted(k for k in old if old[k]!=now[k])==['/images/ramdisk/data','/images/ramdisk/hash-1/value'],'FIT changes')
        need(sha(now['/images/kernel/data'])==KERNEL and sha(now['/images/ramdisk/data'])==result['ramdisk'],'kernel or ramdisk')
        def listing(entries):
            tbl=cpio(gzip.decompress(entries['/images/ramdisk/data']))
            need(len(tbl)==162 and sum(k.endswith('.ko') for k in tbl)==19,'cpio')
            init=tbl.pop('init')[1];del tbl['TRAILER!!!']
            return init,{k:(sha(h),sha(body),m) for k,(h,body,m) in tbl.items()}
        init,entries=listing(now);prior,oldentries=listing(old)
        need(init==material['init'] and init.count(material['early'])==init.count(material['start-hwc2-session.sh'])==1,'published job defaults')
        need(oldentries==entries and sha(prior)==OLD_INIT and len(entries)==160,'other files')
        del old,now
    if reverse:
        with tempfile.TemporaryDirectory(prefix='.inverse-',dir=d) as folder:
            scratch=Path(folder)
            restored=api()(a/FITFILE,a/OUT,scratch,pair,result['ramdisk'],sha(init),prior)
            need(restored['ramdisk']==OLD_RD and restored['transport']['fit_sha']==OLD[0] and restored['transport']['transport_sha']==OLD[1],'reverse')
            for k in (FITFILE,OUT):exact(scratch/k,base/'usb1'/k)
        need(not scratch.exists(),'rollback scratch')
        return dict(restored=restored,byte_match=True,hardware_rollback=False)
    return dict(init=sha(init),start=plan['new_start'],stage2_bytes=SIZE,second_stage=pair[1],fit=pair[0],
                previous_stage2=OLD[1],remaining_padding=result['remaining_fit_padding'],matched_builds=2,
                unchanged_entries=len(entries),early_modules=19,firmware_activated=False,phone_booted=False,distribution=False)
if __name__=='__main__':
    os.umask(0o077)
    d=Path(sys.argv[2]).absolute()
    if sys.argv[1]=='--create':result=create(d,sys.argv[3])
    else:
        need(sys.argv[1] in ['--check','--reverse'],'--create DIR ramN, --check DIR or --reverse DIR')
        result=verify(d,sys.argv[1]=='--reverse')
    print(json.dumps(result,indent=2,sort_keys=True))
