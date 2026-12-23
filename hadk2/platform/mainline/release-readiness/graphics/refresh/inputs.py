#!/usr/bin/env python3
"""Small pinned slice of the 7.2.8 display stack, no full extraction or compilation."""
import sys,os,hashlib,re,tarfile,time,json,subprocess,tempfile
from pathlib import Path
here=Path(__file__).resolve().parent
main=here.parents[2]
BASE='drivers/gpu/drm/'
KMS=BASE+'msm/disp/dpu1/dpu_kms.c'
PANEL=BASE+'panel/panel-xiaomi-m16t-36-02-0a.c'
HOST=BASE+'msm/dsi/dsi_host.c'
MGR=BASE+'msm/dsi/dsi_manager.c'
API='include/drm/drm_mipi_dsi.h'
FILES=[KMS,HOST,MGR,API,BASE+'drm_modes.c',BASE+'drm_connector.c',BASE+'drm_probe_helper.c',BASE+'bridge/panel.c',
    BASE+'drm_atomic_helper.c',BASE+'drm_bridge.c',BASE+'drm_panel.c',BASE+'msm/dsi/dsi.h',
    'include/drm/drm_bridge.h','include/drm/drm_panel.h','include/drm/drm_modes.h','include/drm/drm_connector.h']
def need(ok,s):
    if not ok:raise ValueError(str(s))
def sha(b):return hashlib.sha256(b).hexdigest()
def check(path,h):
    b=path.read_bytes();need(not path.is_symlink() and sha(b)==h,path);return b
def recipes(d):
    folder=d.parent/'inputs/pmaports/device/testing/linux-xiaomi-marble'
    rules=check(folder/'APKBUILD','27863596b715a4337c876d2ff6047cbe343e4cfe0e686c254bf79f11b78dce47').decode()
    pins=re.findall(r'^([0-9a-f]{128})  ([-\w.]+)$',rules,re.M)
    need(len(pins)>=61 and pins[0][1]=='linux-7.2.8.tar.xz','sources')
    return folder,pins
EXTRA=BASE+'msm/disp/dpu1/'
MORE=[BASE+n for n in ('msm/dsi/dsi.c','drm_of.c','drm_mipi_dsi.c',
    'display/drm_bridge_connector.c','drm_bridge_connector.c','drm_atomic_state_helper.c',
    'msm/registers/display/dsi.xml','msm/registers/dsi/dsi.xml','msm/msm_kms.c','msm/msm_atomic.c')]
MORE+=[EXTRA+n+'.c' for n in ('dpu_crtc','dpu_encoder','dpu_encoder_phys_vid','dpu_hw_intf')]
def gather(d,extra=False):
    name='host' if extra else 'pristine'
    out=d/name;out.mkdir()
    wanted=MORE if extra else FILES
    src=d.parent/'inputs/linux-7.2.8.tar.xz'
    expected=recipes(d)[1][0][0]
    result={}
    # A single worker. Limit the compressed stream to 2 MiB/s, then use
    # short pauses in the decompressed stream. Read only named regular files.
    h=hashlib.sha512()
    with src.open('rb') as f:
        while chunk:=f.read(262144):
            h.update(chunk)
            time.sleep(.125)
    need(h.hexdigest()==expected,'Linux archive')
    print('archive=matched',flush=True)
    import lzma
    class Paced:
        def __init__(self,f):self.f=f
        def read(self,n):
            b=self.f.read(n)
            if b:time.sleep(len(b)/16500000)
            return b
    with lzma.open(src,'rb') as f,tarfile.open(fileobj=Paced(f),mode='r|',bufsize=262144) as tar:
        for entry in tar:
            key=entry.name.removeprefix('linux-7.2.8/')
            if extra and key.startswith(BASE+'panel/'):break
            if key not in wanted and not (extra and key.startswith(BASE+'msm/') and key.endswith('/dsi.xml')):continue
            need(key not in result and entry.isfile() and 0<entry.size<550000,key)
            data=tar.extractfile(entry).read()
            dest=out/key;dest.parent.mkdir(exist_ok=True,parents=True)
            with dest.open('xb') as stream:stream.write(data)
            result[key]=sha(data)
            print(key,len(data),flush=True)
            if len(result)==len(wanted):break
    if extra:
        need(MORE[0] in result and len(result)>=8,'missing DSI or DPU')
    else:need(set(result)==set(FILES),set(FILES)-set(result))
    (d/(name+'.json')).write_text(json.dumps(result,sort_keys=True,indent=2)+'\n')
if __name__=='__main__':
    os.umask(0o077)
    d=Path(sys.argv[2]).resolve()
    need(os.getuid()!=0 and d.name=='display-rates-20261219','private workspace')
    need(sys.argv[1] in ('--extract','--host'),'--extract|--host DIR')
    gather(d,sys.argv[1]=='--host')
