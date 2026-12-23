#!/usr/bin/env python3
"""Verify the private boot pair and all eight channels without booting it."""
from adc import sha,derive,tree,check,here,table,read_fdt,adc
from pair import Mapped,capsule,INIT,FIT,BOOT,OFF,PAGE,FDT
from pathlib import Path
import mmap,contextlib,hashlib,json,sys,re,struct
def check_fit(old,original,live,fit,board):
    info=read_fdt(original);changed=read_fdt(fit)
    check(info.keys()==changed.keys(),'FIT contents')
    check({k for k in changed if info[k]!=changed[k]}=={'/images/fdt/data','/images/fdt/hash-1/value'},'scope')
    for key in ('kernel','ramdisk','fdt'):
        base='/images/'+key+'/'
        check(hashlib.sha256(changed[base+'data']).digest()==changed[base+'hash-1/value'],key)
    check(sha(changed['/images/ramdisk/data'])==INIT and changed['/images/fdt/data']==board,'rescue or DT')
    code,dt=capsule['decode'](live);previous,old_dt=capsule['decode'](old)
    check(dt==old_dt and previous.replace(FIT.encode(),sha(fit).encode())==code,'loader change')
    check(live[:8]==old[:8] and live[12:PAGE]==old[12:PAGE],'v4 header')
    check(memoryview(live)[OFF:OFF+len(fit)]==memoryview(fit) and not any(live[OFF+len(fit):]),'transport')
    check(len(live)==len(old)==34607104 and len(fit)==len(original)==33557032,'boot sizes')
    sizes=struct.unpack_from('>10I',fit)
    padding=len(fit)-sizes[3]-sizes[8]
    check(padding==551504 and not any(fit[-padding:]),'capacity')
    check(b'expected_fit_sha='+sha(fit).encode()+b'\x00' in code,'loader digest')
    check(b'fit_blocks=2001\x00' in code or b'fit_blocks=0x2001\x00' in code,'block count')
    return padding

def verify(d):
    docs=derive(d,False)
    check(docs==json.loads((d/'adc.json').read_text()),'sensor data')
    board=(d/'offline-12-inputs.dtb').read_bytes()
    check(sha(board)==FDT,'target hash')
    fields=tree(board)
    labels={int(f.split('/')[-2].split('@')[1],16):v.rstrip(b'\x00').decode() for f,v in fields.items()
            if f.startswith(adc+'/channel@') and f.endswith('/label')}
    script=(here/'board-state.sh').read_text().split("<<'SENSORS'\n")[1].split('\nSENSORS')[0]
    check(len(labels)==12 and labels=={int(i,16):label for i,label in (line.split() for line in script.splitlines())},'post-boot controls')
    check((d/'adc-gate-20261219-061305.log').read_text().splitlines()==[
         'boot=717ffe79-92d6-44ea-80ed-e52a7fd3abc7','kernel=7.2.8','board_observation=blocked|reason=unchanged-boot'],'old boot accepted')
    check((d/'pair1.json').read_bytes()==(d/'pair2.json').read_bytes(),'two builds')
    result=json.loads((d/'pair1.json').read_text())
    check(result['stale_combinations_rejected']==2 and result['boot']=='d58bd0cf6a4e09634605446eaf69f1e1dce39572fddd4788e5dfcf965d77e61b' and result['fit']=='998232f804680e1880b8901872f5a50049780a4139a7c60ae0ed2785c763d962','candidate identities')
    check(not result['flashed'] and not result['phone_boot'] and result['dt']==FDT,'trial scope')
    base=d.parent/'usb-lab-20261219-rollback/p4'
    with contextlib.ExitStack() as stack:
        def mapped(folder,kind,want):
            f=folder/('offline-only.'+kind+'.bin')
            check(not f.is_symlink() and f.is_file(),f)
            fd=stack.enter_context(f.open('rb'))
            b=stack.enter_context(Mapped(fd.fileno(),0,access=mmap.ACCESS_READ))
            check(sha(b)==want,f)
            return b
        old=mapped(base,'boot',BOOT);original=mapped(base,'fit',FIT)
        for folder in (d/'adc-trial1',d/'adc-trial2'):
            live=mapped(folder,'boot',result['boot']);fit=mapped(folder,'fit',result['fit'])
            check(check_fit(old,original,live,fit,board)==result['padding'],'padding')
        bad=(d/'rejected-header/test-first-page.bin').read_bytes()
        check(bad[:8]==live[:8] and bad[12:]==live[12:PAGE] and len(bad)==PAGE,'bad header trace')
        n,=struct.unpack_from('<I',bad,8)
        check(PAGE+n>=OFF and struct.unpack_from('>I',bad,8)[0]==struct.unpack_from('<I',live,8)[0],'invalid endian was not blocked')
    return dict(boot=result['boot'],fit=result['fit'],dt=FDT,unchanged_initramfs=INIT,changed_fit_fields=2,paired_outputs=2,
                byte_identical=True,unchanged_live_boot_rejected=True,bad_header_rejected=True,
                same_kernel=True,activated=False,firmware_accepted=False,board_tested=False,verified_adc_placement=False)
if __name__=='__main__':print(json.dumps(verify(Path(sys.argv[1]).resolve()),sort_keys=True,indent=2))
