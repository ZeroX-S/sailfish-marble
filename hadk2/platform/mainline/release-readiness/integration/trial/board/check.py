"""Replay the fixed-size stage from each input and reject a lossy generic FIT."""
import os,sys,struct,json,tempfile,subprocess,hashlib,gzip,contextlib
from pathlib import Path
from refresh import (api,factory,roots,compare,sha,read_fdt,read_layout,need,checked,regular,
    FITFILE,OUT,SOURCE,TRANSPORT,BOARD,UPDATED,MODEL,KEY,FDT,ZIMAGE,RD,ARGS,IMAGE,SIZE,
    cmdline,origin,independent,board_delta,encode)
from transport import check_header,retained_images
NEW='02e1a4866809a2012ea5c4a2f5b0e16d7766fec8d14cdab764b29986b6dd996e'
WRAPPED='6d2cfebb56157e8643fdd8b855b9617fc7caafc35e8f8ee70a26f438d1321e70'
def differences(old,new):
    a=read_fdt(old)
    b=read_fdt(new)
    return dict(added=len(b.keys()-a.keys()),deleted=len(a.keys()-b.keys()),
        modified=sum(a[k]!=b[k] for k in a.keys()&b.keys()))
def incorrect(out,tree,reject):
    # Keep the invalid build in a dedicated negative fixture. It must be rejected
    # independently for board, image identity and stage size.
    base=out/'rejected-base-dtb'
    p=base/'invalid-artifact.bin'
    q=base/'invalid-transport.bin'
    regular(p);regular(q)
    bad=p.read_bytes()
    need(sha(bad)=='c1e4ccdfc5010bd2fd3799ccbae229d96a1d0a4cd2930d11864d46e42c1eed08','negative FIT')
    with q.open('rb') as file:
        head=file.read(4096)
        file.seek(0)
        need(hashlib.file_digest(file,'sha256').hexdigest()=='351c27be23565aebd9cc22ca244bbd8fb8cdf051b30da67e6b18d4dbc627fefe','negative USB')
    blob=bytes(read_fdt(bad)[FDT])
    api['verify_kgsl_device_tree'](blob,require_model=True)
    delta=differences(tree,blob)
    need(delta==dict(added=13,deleted=273,modified=531),'rejected changes')
    reject('missing board devices',board_delta,tree,blob)
    reject('panel variant',api['verify_panel_0b_device_tree'],blob)
    reject('disabled RTC',api['verify_rtc_read_at_boot'],blob)
    reject('wrong loader size',check_header,head,len(bad),q.stat().st_size)
    reject('false release label',api['verify_legacy_inputs'],base/'Image','7.2.8',api['BOOTARGS'])
    reject('trial cmdline in legacy builder',api['verify_legacy_inputs'],base/'Image','7.2.8',(base/'bootargs').read_text())
    need(q.stat().st_size-SIZE==2113536,'too large')
    return {**delta,'total':sum(delta.values()),'excess_bytes':q.stat().st_size-SIZE}
def check(out,archive=False):
    system,kernel,pair=roots(out)
    if archive:receipt=retained_images(pair)
    else:origin(pair)
    model=factory['compare'](out.parent/'adreno-20261220')
    need(model['corrected']==UPDATED and model['historical']==BOARD and model['model']==MODEL,'factory profile')
    ref=json.loads(checked(system/'first-image.json','eee3b3942c2d8c430b3946aefa6460f33f8bc2e1ddf69941b519faa422e4af00'))['first_start']['transport']
    items=[]
    with contextlib.ExitStack() as resources:
        second=system/'ram2'
        if archive:
            folder=Path(__file__).resolve().parents[2]/'android-init/second-stage'
            sys.path.insert(0,str(folder))
            from recreate import restore
            _,second=resources.enter_context(restore(system))
            receipt['second_source']='regenerated-in-tmp-from-predecessor'
        for n in (1,2):
            tag='pair'+str(n)
            record=compare(system/'ram1' if n==1 else second,out/tag,kernel,ref,system=system)
            need(record['transport']['fit_sha']==NEW and record['transport']['transport_sha']==WRAPPED,'pinned output')
            need((out/tag/'record.json').read_bytes()==encode(record),'unverified record')
            items.append(record)
    need(items[0]==items[1] and items[0]['fit_padding']==247848,'build mismatch')
    for name in (FITFILE,OUT):
        with (out/'pair1'/name).open('rb') as a,(out/'pair2'/name).open('rb') as b:
            while chunk:=a.read(524288):need(b.read(len(chunk))==chunk,'build repeat')
            need(not b.read(1),'unexpected tail')
    independent(out,out/'pair1'/OUT)
    # Re-read the emitted fields as actual data, without decoding ARM64 code.
    fit=(out/'pair1'/FITFILE).read_bytes()
    wrapped=(out/'pair1'/OUT).read_bytes()
    original=(system/'ram1'/FITFILE).read_bytes()
    t=bytes(read_fdt(original)[FDT])
    new=bytes(read_fdt(fit)[FDT])
    args=bytes(read_fdt(new)['/chosen/bootargs'])
    need(args==cmdline(pair)+b'\0' and sha(args)==ARGS,'cmdline')
    checks=[]
    def reject(reason,op,*vals,**opts):
        try:op(*vals,**opts)
        except ValueError:checks.append(reason);return
        raise ValueError('invalid input accepted '+reason)
    bad=incorrect(out,t,reject)
    reject('model missing',board_delta,t,t)
    reject('older renderer name',board_delta,t,new.replace(b'Adreno725v1',b'Adreno730v3'))
    reject('stale label',read_layout,wrapped,fit,SOURCE)
    reject('old FIT in new wrapper',read_layout,wrapped,original,SOURCE)
    for i in (0,8,12,16,20,24,40,44,1580,4095):
        h=bytearray(wrapped[:4096])
        h[i]^=1
        reject('header '+str(i),check_header,h,len(fit),SIZE)
    for size in [SIZE-1,SIZE+1,SIZE-4096,SIZE+4096]:
        reject('size '+str(size),check_header,wrapped[:4096],len(fit),size)
    # Recompute outer digests to make sure the component hashes matter.
    for key in [FDT,ZIMAGE,RD]:
        component=read_fdt(fit)[key]
        offset=fit.index(bytes(component[:128]))+80
        broken=bytearray(fit)
        broken[offset]^=1
        reject('internal '+key,read_layout,wrapped[:4096]+broken+wrapped[4096+len(broken):],broken,sha(broken))
    reject('nonzero v4 padding',read_layout,wrapped[:-1]+b'1',fit,NEW)
    legacy=out.parent/'.kernel-copy-casefold/Image'
    with legacy.open('rb') as fp:
        need(hashlib.file_digest(fp,'sha256').hexdigest()=='6f437370676472a3f5d49188ab04618915d6d0d03338e84a91e1a43105d61452','7.2.8 legacy control')
    api['verify_legacy_inputs'](legacy,'7.2.8',api['BOOTARGS'])
    report=dict(candidate=items[0],matched_bytes=True,paired_sources=2,independent_android_v4=True,
        property_delta=differences(t,new),invalid_rebuild=bad,rejected=checks,arm64_legacy_control=True,
        trial_root_required='marble-trial10',trial_root_staged_on_phone=False,hardware_tested=False,
        bootloader_executed=False,physical_rollback=False,release_accepted=False)
    if archive:
        need(json.loads((out/'verified.json').read_bytes())==report,'pre-archive board result changed')
        report['recovery_material']=receipt
    return report
if __name__=='__main__':
    os.umask(0o077)
    need(sys.argv[2:] in ([],['--retained']),'DIR [--retained]')
    print(encode(check(Path(sys.argv[1]).resolve(),bool(sys.argv[2:]))).decode(),end='')
