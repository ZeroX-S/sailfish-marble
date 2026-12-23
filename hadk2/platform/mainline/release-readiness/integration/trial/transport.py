"""Offline USB staging layout for the *unchanged* historical RAM loader.
No USB, partition or phone API. No invocation of recovery or flashing tools.
"""
import runpy,zlib
from reconstruct import *

FIRST='8baddcae203703bf45baa19ae97ec844893d3d00d4a6d7cbb55798819acb05ea'
PREVIOUS='e93b8c7ab327343ca52f6b16574e57b78cedeee21da299f9d0528997bcd1449a'
RESCUE_FIT='6b860edba961fedd2b55419fd78cdc0aacb5622d030471676173e0c99faf4d30'
HIST='2a649a77-3903-4211-bec6-4c38475c70f0'
SIZE=33562624
ENTRY=0xa76400000
MKBOOT='021f2d960b2d3158a9df2ff6255f1140cebb09bc09f4886373438f2919559cd9'
OUT='offline-only.usb.bin'
TRACES={'stage1-fastboot.log':'e965e996eddf0a0f8dafef622564591aa53f9ab96f5bf0ce3d21ca16bfac856f',
        'stage2-transfer.log':'39ec9726515705f1a27365484de9584c94912931ac8532dfc20e390918c13727',
        'stage2-continue.log':'6b09f23ff4d098ed0e33c51fda12bf1caa52970ea66b9a3d4cd1b60f2136eddf',
        'rescue-identity.log':'f1854163b0c33d5ccf8c8de210372e1220def8cc03d60e8e83205cabf0d0d66c'}

RESCUE_DIR='wave11i-ui-audio-ozwpswhz/readonly-rescue'

def verify_images(rr):
    log=rr/'live-recovery-20261216-194851'
    # Read only the handoff image list, never apply the historical procedure.
    archive=json.loads(checked(log/'manifest.json','91a2b1c3c4f59b34b073d99726a78f41ce34273560b383c91964b6162d0ef427'))
    meta=json.loads(checked(log/'action-state.json','8450e3690542664450a3e67adcde2bbc6c02f2818cddb32a9be38c3e3a659f51'))
    first,second=archive['handoff_images']
    need([first['sha256'],first['bytes'],second['sha256'],second['bytes']]==[FIRST,733184,PREVIOUS,SIZE],'history')
    need(checked(log/'rescue-identity.log',TRACES['rescue-identity.log']).decode().splitlines()==['7.2.8',HIST,'readonly_rescue_root=ready|pv=sda33|pv_ro=1|lv=sailfish-root|lv_ro=1|mount=ro,noload|home=unmounted'],'RAM boot identity')
    need(all(meta[k] is True for k in ['stage1_started','stage1_verified','stage2_started','stage2_handoff_requested']),'historical actions')
    original=rr/first['path']
    binary=checked(original,FIRST)
    loader,board=capsule['decode'](binary)
    need(sha(board)==LOADER_DT and sha(loader)=='432d37d1333bc998b60ef58f4b41392eb55ae598b6f8f6283e5dd662b837e450','first stage')
    need(member(loader,b'bootcmd')==b'setenv filesize; setenv marble_fastboot_continued; if fastboot -l $fastboot_addr_r usb 0; then run marble_boot_after_usb; fi; reset','first command')
    need(member(loader,b'marble_expected_fit_size')==b'2002000' and int(b'2002000',16)==SIZE,'fixed transport')
    want=(b'if test "$marble_fastboot_continued" = yes && test "$filesize" = "$marble_expected_fit_size" && '
          b'test "$kernel_addr_r" = a76400000; then echo marble_uboot_handoff=usb-unregistered; '
          b'setenv bootargs; setexpr marble_fit_addr $fastboot_addr_r + 1000; bootm $marble_fit_addr; '
          b'else echo marble_uboot_handoff=blocked-staging-or-layout; fi')
    need(member(loader,b'marble_boot_after_usb')==want and b'marble_read_fit=' not in loader,'USB handoff only')
    return original,rr/second['path'],rr/'fit-transport/readonly-rescue.itb'

def origin(d):
    # Full historic transfer evidence remains mandatory for the original operation.
    rr=work(d)/RESCUE_DIR
    original,reference,fit=verify_images(rr)
    log=rr/'live-recovery-20261216-194851'
    stages=[checked(log/k,h).decode() for k,h in TRACES.items()]
    need(stages[0].count('OKAY')==2 and '(716 KB)' in stages[0] and '(32776 KB) OKAY' in stages[1] and
         'Resuming boot' in stages[2] and stages[2].count('OKAY')==1,'old transfer')
    src=checked(original.parent/'SOURCE','6c853e734c525fc6cde833ab22bebbf0acb528a0b692d7ea51e4c8ae46321052').decode()
    conf=checked(original.parent/'config','22f2c5e1a635ca9d96d0ab123d693ca12d72e71096d8a1ca0488eba0d1d0080d').decode().splitlines()
    need('mode=post-usb\nfit_transport_bytes=33562624\n' in src,'source')
    for flag in ['CONFIG_FASTBOOT_BUF_SIZE=0x7000000','CONFIG_SYS_BOOTM_LEN=0x8000000','CONFIG_FIT=y',
                 'CONFIG_ENV_IS_NOWHERE=y','CONFIG_GZIP=y','CONFIG_SHA256=y','# CONFIG_FIT_SIGNATURE is not set']:
        need(flag in conf,flag)
    return reference,fit

def retained_images(d):
    # Offline board checks can revalidate the entire binary contract from
    # retained artifacts. Never substitute another run's transfer logs here.
    rr=work(d)/'release-staging-20261220/retained'/RESCUE_DIR
    original,reference,fit=verify_images(rr)
    with contextlib.ExitStack() as stack:
        raw=mapped(stack,reference)
        tree=mapped(stack,fit)
        info,_=read_layout(raw,tree,RESCUE_FIT)
        need(info['transport_sha']==PREVIOUS,'historical reference')
    return dict(source='retained-images',stage1=FIRST,stage2=PREVIOUS,rescue_fit=RESCUE_FIT,
                loader_bytes=original.stat().st_size,transfer_log_replayed=False,
                loader_build_inputs_verified=False,hardware_revalidated=False)

def v4_header(n):
    b=bytearray(PAGE)
    struct.pack_into('<8sIIII',b,0,b'ANDROID!',n,0,0,1584)
    struct.pack_into('<I',b,40,4)
    return bytes(b)

def check_header(head,n,size):
    need(head==v4_header(n),'outer fields')
    need(PAGE+((n+PAGE-1)//PAGE)*PAGE==SIZE==size and size<=0x7000000,'size guard')

def read_layout(img,fit,want):
    check_header(img[:PAGE],len(fit),len(img))
    need(memoryview(img)[PAGE:PAGE+len(fit)]==memoryview(fit) and not any(img[PAGE+len(fit):]),'staging content')
    need(sha(fit)==want and struct.unpack_from('>II',fit)==(0xd00dfeed,len(fit)),'wrong role or header')
    fields=read_fdt(fit)
    need(bytes(fields['/configurations/default'])==b'marble\0','default')
    for part in ('kernel','fdt','ramdisk'):
        path='/images/'+part+'/'
        need(bytes(fields['/configurations/marble/'+part])==part.encode()+b'\0' and fields[path+'arch']==b'arm64\0','ARM64')
        need(fields[path+'hash-1/algo']==b'sha256\0' and
             hashlib.sha256(fields[path+'data']).digest()==fields[path+'hash-1/value'],part)
        need(fields[path+'compression']==(b'gzip\0' if part=='kernel' else b'none\0'),'compression')
    need(all(int.from_bytes(fields['/images/kernel/'+k],'big')==ENTRY for k in ('load','entry')),'entry')
    kernel=fields['/images/kernel/data']
    arm=zlib.decompressobj(31).decompress(kernel[:16384],64)
    off,image_size,flags=struct.unpack_from('<QQQ',arm,8)
    need(arm[56:60]==b'ARMd' and off==0 and flags==10 and ENTRY%0x200000==0,'Image header')
    plain=int.from_bytes(kernel[-4:],'little')
    need(plain<=image_size<=0x8000000,'Image extent')
    dt=read_fdt(bytes(fields['/images/fdt/data']))
    need(b'xiaomi,marble' in bytes(dt['/compatible']).split(b'\0'),'board')
    banks=list(struct.iter_unpack('>QQ',dt['/memory/reg']))
    usable,=[(a,n) for a,n in banks if a<=ENTRY and ENTRY+image_size<=a+n]
    protected={p:bytes(b) for p,b in dt.items() if p.startswith(('/reserved-memory/','/memory/','/chosen/framebuffer@'))}
    for k,v in protected.items():
        if k.startswith('/reserved-memory/') and k.endswith('/reg'):
            need(all(start+size<=ENTRY or start>=ENTRY+image_size for start,size in struct.iter_unpack('>QQ',v)),k)
    args=bytes(dt['/chosen/bootargs'])
    return dict(transport_sha=sha(img),fit_sha=want,fit_bytes=len(fit),tail_padding=len(img)-PAGE-len(fit),
                kernel_entry=hex(ENTRY),arm64_image_span=image_size,kernel_uncompressed=plain,
                dt_memory_banks=len(banks),containing_bank=[hex(z) for z in usable],
                retained_layout_fields=len(protected),bootarg_sha=sha(args)),protected

def compare(d,out,create):
    reference,ref_fit=origin(d)
    helper=HERE.parents[2]/'build-fit-transport.py'
    checked(helper,'bd43c3ff22314cd8d0382464b88e1cd4282c577679ca576366f3575e5fe0b586')
    util=runpy.run_path(str(helper))
    with contextlib.ExitStack() as stack:
        old=mapped(stack,reference);base=mapped(stack,ref_fit)
        origin_info,layout=read_layout(old,base,RESCUE_FIT)
        need(origin_info['transport_sha']==PREVIOUS,'historical readback')
        trial=d/'pair1'/FITFILE
        fit=mapped(stack,trial)
        need(sha(fit)==NEW_FIT and util['image_size'](fit)==SIZE,'trial FIT')
        if create:
            with out.open('xb') as f:
                f.write(v4_header(len(fit)))
                for pos in range(0,len(fit),1048576):
                    f.write(fit[pos:pos+1048576]);time.sleep(.03)
                f.write(bytes(SIZE-f.tell()))
        need(out.is_file() and not out.is_symlink() and out.stat().st_mode&0o077==0,'offline file')
        wrapped=mapped(stack,out)
        trial_info,control=read_layout(wrapped,fit,NEW_FIT)
        need(control==layout and trial_info['bootarg_sha']==sha((d/'derived/bootargs').read_bytes()),'memory or args')
        need(trial_info['transport_sha']==util['verify_transport'](out,memoryview(fit),SIZE),'transport helper')
        # Verify two identically sized transport files are never interchangeable.
        rejected=0
        for blob,part,pin in [(old,base,NEW_FIT),(wrapped,fit,RESCUE_FIT)]:
            try:read_layout(blob,part,pin)
            except ValueError as err:
                need(str(err)=='wrong role or header','role');rejected+=1
            else:raise ValueError('wrong role accepted')
        for field in [0,8,12,16,20,24,40,44,1580,4095]:
            header=bytearray(wrapped[:PAGE]);header[field]^=1
            try:check_header(header,len(fit),SIZE)
            except ValueError:rejected+=1
            else:raise ValueError('header corruption')
        for size in (SIZE-1,SIZE+1,SIZE-PAGE,SIZE+PAGE,34607104):
            try:check_header(wrapped[:PAGE],len(fit),size)
            except ValueError:rejected+=1
            else:raise ValueError('transport length')
    return dict(original=origin_info,trial=trial_info,first_sha=FIRST,unchanged_stage1=True,prior_boot=HIST,
                stage2_offset=PAGE,transport_bytes=SIZE,rejected=rejected,source='RAM',first_stage_reset_on_return=True,
                fit_signature=False,trial_selected_by_host_digest_only=True,ufs_loader_used=False,
                phone_contact=False,trial_booted=False,hardware_recovery_accepted=False,production_approved=False)

def independent(d,ref):
    root=d.parent.parent/'marble/console-independent-bddf3c00b57115f2/tools'
    with tempfile.TemporaryDirectory(prefix='.aosp-',dir=d) as tmp:
        folder=Path(tmp);(folder/'gki').mkdir()
        for name,h in [('mkbootimg.py',MKBOOT),('gki/generate_gki_certificate.py','6ee0b2e3c3323ae8fccf326bf9a526451eac977005efabf7d129b3063bcfb945')]:
            (folder/name).write_bytes(checked(root/name,h))
        new=folder/'transport.bin'
        subprocess.run([sys.executable,'-B','-S','-E',str(folder/'mkbootimg.py'),'--header_version','4','--pagesize','4096',
                        '--kernel',str(d/'pair2'/FITFILE),'-o',str(new)],cwd=folder,timeout=14,check=True)
        with new.open('rb') as a,ref.open('rb') as b:
            while True:
                data=a.read(1048576)
                need(data==b.read(1048576),'AOSP disagreement')
                if not data:break
                time.sleep(.02)
    need(not folder.exists(),'independent cleanup')

def transport(d,create):
    work(d)
    target=d/OUT
    if create:
        need(not os.path.lexists(target),'output already exists')
        with tempfile.TemporaryDirectory(prefix='.stage-',dir=d) as tmp:
            local=Path(tmp)/OUT
            result=compare(d,local,True)
            independent(d,local)
            os.link(local,target)
    else:
        result=compare(d,target,False)
        independent(d,target)
    result['aosp_mkbootimg']=MKBOOT
    result['independent_byte_match']=True
    return result
if __name__=='__main__':
    os.umask(0o077)
    need(len(sys.argv)==3 and sys.argv[1] in ('--prepare','--check'),'--prepare or --check DIR')
    print(json.dumps(transport(Path(sys.argv[2]).absolute(),sys.argv[1]=='--prepare'),sort_keys=True,indent=2))
