#!/usr/bin/env python3
"""Rebase only the selected scripts, preserving the validated kernel, board DT,
USB modules, login policy, and pinned public-key record. No partition access."""
import argparse,sys,runpy,stat,struct,subprocess,gzip,tempfile,os,hashlib,json
from pathlib import Path
if not __debug__:sys.exit('do not disable validation')
here=Path(__file__).resolve().parent
capsule=runpy.run_path(str(here.parent/'transport/capsule.py'))
api=capsule['api'];sha=capsule['sha'];check=capsule['require'];fdt=capsule['pair']['properties']
PAGE=capsule['PAGE'];OFF=capsule['OFF']
base_fit='a3331646c4b2bbe3554dbeed1ac93c1d0bffa8a70576ae17ab9cabd4ed94ede6'
base_transport='83eb181fb374e50644f5265cf373c21bb6febb3ada6e288153685b9916241292'
replace={
    'init':'b7914f89779775c149db1890ed9c46d3f40a2efad09a06a64fbf2028b10c418d',
    'recovery':'5895d07cf26c7e3eeab2993b36a6d9c70e3bf0e685e04594a1f4a13053ce9975',
    'android/marble-initrd/usb-ecm-witness':'668cd85ab78450b6abdb001d9a64627072e660516b6cba4ea1062dd9736f6adf'}
witness='android/marble-initrd/usb-witness'
witness_old='0f8c789c48d0934f1a5a1ca6a698d5dd99776a6ef628bfadd12feb31c2c83621'
def targets(early):
    return {**replace,witness:witness_old} if early else replace
def source(key,protect):
    return here/('init-p2' if key=='init' and not protect else Path(key).name)
def files(data):
    rows=list(api['entries'](data));index={k:(h,v,m) for k,h,v,m in rows}
    check(len(index)==len(rows)==161,'duplicate path or extra files')
    return index
def rewrite(payload,early=False,protect=False):
    replace=targets(early)
    out=bytearray()
    for key,header,body,mode in api['entries'](payload):
        if key=='TRAILER!!!':
            out.extend(header[:(110+len(key)+4)&~3]);break
        if key in replace:
            check(sha(body)==replace[key] and stat.S_ISREG(mode) and mode&0o111,key)
            path=source(key,protect);body=path.read_bytes()
            subprocess.run(['sh','-n',path],check=True)
            check(body.startswith(b'#!/') and b'\0' not in body and b'dummy_udc' not in body,path)
            header=header[:54]+f'{len(body):08X}'.encode()+header[62:]
        out.extend(header);out.extend(body);out.extend(bytes(-len(body)%4))
    out.extend(bytes(-len(out)%512))
    return bytes(out)
def verify(before,after,early=False,protect=False):
    replace=targets(early)
    orig=files(before);upd=files(after)
    check(upd.keys()==orig.keys(),'unexpected contents')
    changed={}
    for k,(hdr,b,m) in upd.items():
        h0,b0,m0=orig[k]
        if k=='TRAILER!!!':continue
        check(hdr[:54]+hdr[62:]==h0[:54]+h0[62:] and m0==m,k)
        if k in replace:
            check(sha(b0)==replace[k] and b==source(k,protect).read_bytes(),k)
            changed[k]=sha(b)
        else:check((hdr,b)==(h0,b0),k)
    check(changed.keys()==replace.keys(),'scope mismatch')
    check(sum(k.endswith('.ko') for k in upd)==19,'module inventory')
    check((upd['root/.ssh/authorized_keys'][2]&0o777)==0o600,'key policy')
    check(not any('dummy_hcd' in x or x.startswith('lab/') or 'test-id' in x for x in upd),'test payload leak')
    return changed
def build(base,out,early=False,protect=False):
    check(not out.exists(),'fresh output path required')
    old=(base/'offline-only.boot.bin').read_bytes()
    fit=(base/'offline-only.fit.bin').read_bytes()
    check(sha(fit)==base_fit and sha(old)==base_transport,'unverified source')
    loader,board=capsule['decode'](old)
    capsule['layout'](loader,fit,old)
    props=fdt(fit)
    initial=gzip.decompress(props['/images/ramdisk/data'])
    updated=rewrite(initial,early,protect);changes=verify(initial,updated,early,protect)
    blob=gzip.compress(updated,mtime=0,compresslevel=9)
    keys={'/images/ramdisk/data':blob,'/images/ramdisk/hash-1/value':hashlib.sha256(blob).digest()}
    # Strip only the known trailing FIT padding. Restore it after rebuilding.
    head=struct.unpack_from('>10I',fit)
    used=head[3]+head[8]
    check(not any(fit[used:]),'nonzero FIT padding')
    trimmed=fit[:4]+struct.pack('>I',used)+fit[8:used]
    rebuilt=capsule['pair']['replace_properties'](trimmed,keys)
    check(len(rebuilt)<len(fit),'UFS capacity')
    padding=len(fit)-len(rebuilt)
    newfit=rebuilt[:4]+fit[4:8]+rebuilt[8:]+bytes(padding)
    result=fdt(newfit)
    check(result.keys()==props.keys() and {k for k in props if props[k]!=result[k]}==keys.keys(),'unrelated FIT changes')
    for n in ('kernel','ramdisk','fdt'):
        field='/images/'+n+'/'
        check(hashlib.sha256(result[field+'data']).digest()==bytes(result[field+'hash-1/value']),field)
    check(gzip.decompress(result['/images/ramdisk/data'])==updated,'ramdisk roundtrip')
    tag=('expected_fit_sha='+base_fit).encode()+b'\0'
    check(loader.count(tag)==1,'loader digest record')
    modified=loader.replace(tag,('expected_fit_sha='+sha(newfit)).encode()+b'\0')
    payload=gzip.compress(modified,mtime=0,compresslevel=9)+board
    check(len(payload)+PAGE<OFF,'boot envelope')
    transport=(old[:8]+struct.pack('<I',len(payload))+old[12:PAGE]+payload).ljust(OFF,b'\0')+newfit.ljust(len(old)-OFF,b'\0')
    check(capsule['decode'](transport)==(modified,board) and len(old)==len(transport),'loader change')
    capsule['layout'](modified,newfit,transport)
    for bad in (fit,newfit[:-1]+b'\1'):
        try:capsule['layout'](modified,bad,transport)
        except ValueError as err:check(str(err)=='U-Boot digest',err)
        else:raise ValueError('invalid FIT accepted')
    info=dict(boot=sha(transport),fit=sha(newfit),initramfs=sha(blob),kernel_sha256=sha(gzip.decompress(result['/images/kernel/data'])),
        dt=sha(result['/images/fdt/data']),version=capsule['RELEASE'],changed=changes,other_records=160-len(changes),
        modules_preserved=19,original_key_preserved=True,test_module_included=False,device_booted=False,
        boot_bytes=len(transport),fit_bytes=len(newfit),padding=padding,loader_code_unchanged=True)
    out.mkdir()
    (out/'offline-only.fit.bin').write_bytes(newfit)
    (out/'offline-only.boot.bin').write_bytes(transport)
    (out/'report.json').write_text(json.dumps(info,indent=2,sort_keys=True)+'\n')
    print(f'recovery_bundle=verified|scripts={len(changes)}|unchanged={160-len(changes)}|hardware_boot=0|fit='+info['fit'])
if __name__=='__main__':
    parser=argparse.ArgumentParser()
    choices=parser.add_mutually_exclusive_group()
    choices.add_argument('--early-ecm',action='store_true')
    choices.add_argument('--protect-volumes',action='store_true')
    parser.add_argument('base',type=Path)
    parser.add_argument('out',type=Path)
    args=parser.parse_args()
    os.umask(0o077);build(args.base,args.out,args.early_ecm,args.protect_volumes)
