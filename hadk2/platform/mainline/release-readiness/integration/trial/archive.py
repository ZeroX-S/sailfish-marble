"""Independent readback against both offline builds and the A-slot witness."""
from reconstruct import *
from derive import guard

def digest_index(raw):
    table=cpio(raw)
    need(len(table)==162 and sha(table['bin/busybox'][1])==BB and sha(table['bin/marble-window'][1])==APP,'newc layout')
    h,body,m=table['init']
    items={k:(sha(header),sha(b),mode) for k,(header,b,mode) in table.items() if k not in ('TRAILER!!!','init')}
    need(len(items)==160 and sum(k.endswith('.ko') for k in items)==19 and 'recovery' in items,'preserved files')
    return items,h[:54]+h[62:],body

def check_env(before,after):
    a,b=before.split(b'\0'),after.split(b'\0')
    need(len(a)==len(b) and len(before)==len(after),'environment lengths')
    diff=[s.split(b'=',1)[0] for s,t in zip(a,b) if s!=t]
    need(diff==[b'bootargs',b'bootcmd',b'expected_fit_sha'],'loader changes')
    need(member(after,b'bootargs')==member(before,b'bootargs')+ARGS,'appended policy')
    command=member(after,b'bootcmd')
    for n in (b'echo find &&',b'echo read &&',b'echo sha;'):
        need(command.count(n)==1,n)
    norm=lambda s:re.sub(rb'echo (?:step=)?(?:find|read|hash|sha)(?:_ok)?(?= &&|;)',b'echo notice',s)
    need(norm(command)==norm(member(before,b'bootcmd')),'loader behavior')
    need(b'boot_a ' in member(after,b'marble_find_boot') and b'boot_b ' not in member(after,b'marble_find_boot'),'fixed A')
    need(member(after,b'expected_fit_sha')==NEW_FIT.encode(),'pin')
    return [k.decode() for k in diff]

def verify(d):
    w=work(d)
    out=d/'pair1'; other=d/'pair2'; base=w/'early-log-20261219/bundle1'
    rec=json.loads(checked(out/'report.json','360e6861ceb0830c48866065ffd8cde93cad5d846292e71f3488758b49b0e5d5'))
    need(rec==json.loads((other/'report.json').read_bytes()),'reports')
    for name,digest in [(BOOTFILE,NEW_BOOT),(FITFILE,NEW_FIT)]:
        for path in (out/name,other/name):
            need(not path.is_symlink() and stat.S_ISREG(path.stat().st_mode) and path.stat().st_mode&0o077==0,'private image')
        h=hashlib.sha256()
        with (out/name).open('rb') as a,(other/name).open('rb') as b:
            while True:
                block=a.read(1048576)
                need(block==b.read(1048576),'repeat pair')
                if not block:break
                h.update(block);time.sleep(.021)
        need(h.hexdigest()==digest,'pair output pin')
    with contextlib.ExitStack() as st:
        old=mapped(st,base/BOOTFILE);oldfit=mapped(st,base/FITFILE)
        new=mapped(st,out/BOOTFILE);fit=mapped(st,out/FITFILE)
        need((sha(old),sha(oldfit))==(PAIR,IMAGE),'prior pair')
        prior,pdt=capsule['decode'](old)
        code,dt=capsule['decode'](new)
        need(dt==pdt and sha(dt)==LOADER_DT and old[12:PAGE]==new[12:PAGE],'outer framing')
        changes=check_env(prior,code)
        tree,ram=inspect(code,fit,new)
        oldtree,before=inspect(prior,oldfit,old)
        need(sha(ram)==rec['ramdisk'] and sha(tree)==rec['board'] and sha(code)==rec['loader'],'components')
        need(bytes(read_fdt(tree)['/chosen/bootargs'])==(d/'derived/bootargs').read_bytes(),'board args')
        need((d/'derived/cmdline').read_bytes()==member(code,b'bootargs')+b'\n','loader args')
        entries,h,init=digest_index(gzip.decompress(ram));del ram
        originals,ph,pinit=digest_index(gzip.decompress(before));del before
        need(entries==originals and h==ph and sha(pinit)==INIT and sha(init)==NEW_INIT,'ramdisk contents')
        need(init==render(d,payload(d))==(d/'derived/init').read_bytes(),'new init')
        need(init.count((d/'ram6/guard').read_bytes())==1,'tested guard')
        need(init.count((HERE/'volume.sh').read_bytes().split(b'\n',1)[1])==1,'tested mapping')
        need(sha(oldtree)==BASE_BOARD and board(tree,cmdline(d),True)==oldtree,'DT restored')
        # Reproduce and count the unrelated padding loss in the rejected version.
        rejected=capsule['pair']['replace_properties'](tree,{'/chosen/bootargs':bytes(read_fdt(oldtree)['/chosen/bootargs'])})
        lost=sum(x!=y for x,y in zip(oldtree,rejected,strict=True))
        need(lost==122 and all(y==0 for x,y in zip(oldtree,rejected) if x!=y),'padding witness')
        f=struct.unpack_from('>10I',fit)
        need(len(fit)-f[3]-f[8]==rec['spare']==272148 and not any(fit[f[3]+f[8]:]),'room')
        # Historical bytes from the exact prefix measured on the phone,
        # not the full physical partition or a bootable rollback package.
        current=w/'audio-v9-lifecycle-20261217/paired-boot-development'
        live=mapped(st,current/'boot-audio-v9.img');livefit=mapped(st,current/'paired-audio-fit.itb')
        need(sha(live)==capsule['BASE'],'measured A prefix')
        runtime,_=capsule['decode'](live);capsule['layout'](runtime,livefit,live)
        need(sha(member(runtime,b'bootargs')+b'\n')==PROC_ORIG,'runtime args')
        combinations=[]
        records=[('installed',runtime,livefit,live),('early',prior,oldfit,old),('trial9',code,fit,new)]
        for name,binary,_,_ in records:
            for source,_,image,blob in records:
                if name==source:continue
                try:capsule['layout'](binary,image,blob)
                except ValueError as e:need(str(e)=='U-Boot digest','unrelated rejection')
                else:raise ValueError('mixed loader and image')
                combinations.append([name,source])
        # Keep views contained in this ExitStack. No boot tool is invoked.
        del records
    return dict(pair=rec,base=PAIR,base_fit=IMAGE,source_boot=OBSERVED,loader_fields=changes,
                old_a_prefix=capsule['BASE'],old_a_bytes=34607104,changed_tree_fields=['/chosen/bootargs'],
                changed_cpio=['init'],unrelated_padding_bytes_preserved=lost,identical_builds=2,
                stale_pairs_rejected=combinations,boot_tool_run=False,release_accepted=False)

if __name__=='__main__':
    print(json.dumps(verify(Path(sys.argv[1]).absolute()),sort_keys=True,indent=2))
