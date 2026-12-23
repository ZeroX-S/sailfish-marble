"""Compare the factory and same-device trees with a copy of the trial FDT.
Does not build a kernel, generate an installable transport or contact a device.
"""
from pathlib import Path
import hashlib, json, os, runpy, struct, subprocess, sys, tempfile

HERE=Path(__file__).resolve().parent
GPU='/soc@0/gpu@3d00000'
STOCK='/soc/qcom,kgsl-3d0@3d00000'
MODEL='Adreno725v1'
HISTORIC='3c087d33e29b55c3d968142eab26293c4ee1e1b7fcc3e0d7222eb8bdfff91ca0'
def need(ok,label):
    if not ok:raise ValueError(label)
def sha(b):return hashlib.sha256(b).hexdigest()
def compare(d):
    w=d.parent
    fit=runpy.run_path(str(HERE.parent/'build-fit-ram-boot.py'))
    parse=fit['fit_properties']
    check=fit['verify_kgsl_device_tree']
    with (w.parent/'marble-halium/stock-verified/vendor_boot.img').open('rb') as f:
        header=f.read(2128)
        need(header[:8]==b'VNDRBOOT' and struct.unpack_from('<II',header,8)==(4,4096),'vendor version')
        length,=struct.unpack_from('<I',header,2100)
        rd,=struct.unpack_from('<I',header,24)
        need((rd,length)==(21976040,5725373),'vendor layout')
        f.seek(4096+((rd+4095)//4096)*4096)
        body=f.read(length)
    need(sha(body)=='ee6a79463b7a46553076cdeb0e8e64ba2bfcf2783ff3dfb24b13a877f9830b6c','vendor image')
    for idx in range(7):
        magic,size=struct.unpack_from('>II',body)
        need(magic==0xd00dfeed and 0<size<=len(body),'FDT extent')
        item,body=body[:size],body[size:]
    live=(w.parent/'marble/lineage-live-marble.dtb').read_bytes()
    need(sha(item)=='bfd6985efd62c2382571c02eed6783d6e6a9f75e2cc90f26b5081e6e4f3d5c15','vendor ukee')
    need(sha(live)=='a026a4e7f8f617f7f6d7ce1bafb2e1e2a71817525df6853b4bce0a654e32bb28','same board')
    for image in (item,live):
        p=parse(image)
        need(bytes(p['/qcom,msm-id'])==struct.pack('>II',591,65536),'SoC')
        for name,val in (('gpu-model',MODEL.encode()+b'\0'),('chipid',bytes.fromhex('07030002')),
                         ('ubwc-mode',struct.pack('>I',4)),('min-access-length',struct.pack('>I',32))):
            need(p[STOCK+'/qcom,'+name]==val,name)
        need(bytes(p[STOCK+'/compatible']).split(b'\0')[0]==b'qcom,adreno-gpu-gen7-4-0','GPU core')
    bundle=(w/'halium-loops-20261219/ram1/offline-only.fit.bin').read_bytes()
    need(sha(bundle)=='6e8bebc35ce1dfae945746449cbe99499ca0ddbf7963df52b358d2c66ffb9bd9','trial provenance')
    raw=bytes(parse(bundle)['/images/fdt/data'])
    del bundle
    need(sha(raw)==HISTORIC,'historical FDT')
    before=parse(raw)
    prop=GPU+'/qcom,gpu-model'
    need(prop not in before,'baseline')
    check(raw)
    def reject(blob):
        try:check(blob,require_model=True)
        except ValueError:return
        raise ValueError('accepted wrong board model')
    reject(raw)
    recipe=(HERE.parent/'kgsl-7.2.8/prepare-dtb.sh').read_text()
    need(recipe.count('fdtput -t s "$temporary" "$gpu" qcom,gpu-model '+MODEL+'\n')==1,'recipe')
    with tempfile.TemporaryDirectory(dir=d,prefix='.board-') as t:
        src=Path(t)/'copy.dtb'
        def set_model(s):
            src.write_bytes(raw)
            subprocess.run(['fdtput','-t','s',src,GPU,'qcom,gpu-model',s],check=True,timeout=3)
            return src.read_bytes()
        changed=set_model(MODEL)
        check(changed,require_model=True)
        fit['verify_panel_0b_device_tree'](changed)
        fit['verify_rtc_read_at_boot'](changed)
        after=parse(changed)
        need(after.pop(prop)==MODEL.encode()+b'\0' and before==after,'isolated model change')
        for wrong in ['Adreno730v3','Adreno725','Adreno725v2','']:
            reject(set_model(wrong))
        need(set_model(MODEL)==changed,'FDT repeat')
        subprocess.run(['fdtput','-d',src,GPU,'qcom,gpu-model'],check=True,timeout=3)
        need(parse(src.read_bytes())==before,'restore')
    return dict(factory=sha(item),lineage=sha(live),historical=sha(raw),corrected=sha(changed),
                old_properties_preserved=len(before),model=MODEL,chipid='07030002',ubwc=4,min_access=32,
                mismatched_inputs_rejected=5,rollback_equal_properties=True,booted=False)
if __name__=='__main__':
    os.umask(0o077)
    print(json.dumps(compare(Path(sys.argv[1]).resolve()),sort_keys=True,indent=2))
