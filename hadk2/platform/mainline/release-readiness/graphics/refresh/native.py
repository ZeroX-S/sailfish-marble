#!/usr/bin/env python3
"""Link the two changed paths against an in-memory test endpoint, no DRM, I2C or DSI."""
from baseline import *
from board import evidence
import fcntl
sys.path.insert(0,str(here.parents[1]/'als/events'))
import build
HEADER='include/drm/display/drm_marble_m16t.h'
PATCH='0001-marble-0b-full-modesets.patch'
H='80ededc88707e2258f9bd6c47a206399109b7fc42336451c142710b4d84d0603'
HOSTPIN='f9c64e548326c42687af491142790ff58973947bdea7479a10fbee7a227685f7'
def section(txt,begin,end):
    need(txt.count(begin)==1,begin)
    return txt[txt.index(begin):txt.index(end,txt.index(begin))]
def driver(d):
    with temp_base(d) as (root,data):
        need(json.loads(check(d/'baseline.json','3434baf052a850257721c58b738994b1b19c3927cecbdd51d457da76083cb7d2'))==data,'baseline')
        patch=check(here/PATCH,H)
        keys=[HEADER,PANEL,KMS]
        need(re.findall(rb'^diff --git a/\S+ b/(\S+)$',patch,re.M)==[k.encode() for k in keys],'patch scope')
        apply(root,patch,keys)
        result=snapshot(root)
        need({k for k,v in result.items() if data['base'].get(k)!=v}==set(keys),'delta')
        raw={k:(root/k).read_text() for k in result}
        apply(root,patch,keys,reverse=True)
        need(snapshot(root)==data['base'],'source reversal')
    return raw,{k:result[k] for k in keys}
def host(d):
    extra=json.loads(check(d/'host.json',HOSTPIN))
    need(len(extra)==12,'host checks')
    rows={k:check(d/'host'/k,h).decode() for k,h in extra.items()}
    # These are unmodified upstream files. Only use paths not touched by
    # pmaports or the device stack to infer limits in the initial tree.
    touched=set()
    for name,b in patches(d):
        touched.update({s.decode() for s in re.findall(rb'^\+\+\+ b/(\S+)',b,re.M)}&set(rows))
    for p in touched:rows.pop(p)
    need('<bitfield name="V_TOTAL" low="16" high="31" type="uint"/>' in rows[BASE+'msm/registers/display/dsi.xml'],'DSI total')
    need('devm_drm_of_get_bridge(' in rows[BASE+'msm/dsi/dsi.c'],'DSI lookup')
    need('of_drm_find_bridge(remote)' in rows[BASE+'drm_of.c'],'bridge lookup')
    return sorted(touched)
def inputs(d):
    raw,_=driver(d)
    p=raw[PANEL];m=raw[BASE+'drm_modes.c']
    parts={}
    parts['modes.inc']=section(m,'int drm_mode_vrefresh(','EXPORT_SYMBOL(drm_mode_vrefresh);')
    parts['modes.inc']+='\n'.join(re.findall(r'^#define DRM_MODE_MATCH_.*$',raw['include/drm/drm_modes.h'],re.M))+'\n'
    parts['modes.inc']+=section(m,'static bool drm_mode_match_timings(','EXPORT_SYMBOL(drm_mode_equal);').replace('EXPORT_SYMBOL(drm_mode_match);','')
    parts['modes.inc']+=section(raw[HEADER],'static inline bool marble_m16t_dual(', '#endif')
    parts['modes.inc']+=section(p,'static const struct drm_display_mode xiaomi_m16t_mode =','static int xiaomi_m16t_get_modes(')
    parts['prepare.inc']=section(p,'struct xiaomi_m16t {','static int xiaomi_m16t_on(')
    parts['prepare.inc']+=section(p,'/* M16T 36 0d 0b initialization','static int xiaomi_m16t_off(')
    parts['prepare.inc']+=section(p,'static int xiaomi_m16t_0b_rate(','static const struct drm_display_mode xiaomi_m16t_mode')
    parts['callbacks.inc']=section(p,'struct xiaomi_m16t_bridge {','static const struct drm_bridge_funcs m16t_bridge_funcs')
    parts['sde.inc']=section(raw[KMS],'static int dpu_sde_format_modes(','static int dpu_sde_dsi_mode_properties(')
    parts['test.c']=(here/'test.c').read_text()
    need(not re.search(r'\b(open|ioctl|fopen|system|write|read|socket|mmap|syscall|dlopen|execve|fork|connect|mount|asm)\s*\(', '\n'.join(parts.values())),'memory-only')
    return {k:v.encode() for k,v in parts.items()}
def fixed(d):
    previous=d.parent/'confirmation-20261219/build1'
    hashes=check(previous/'inputs.sha256','daf0c9b7ccb2d9be6c956f25c154c377e2d1d4e9d0f256b4b3d9dc8110e0bc2f').decode()
    parts={}
    for line in hashes.splitlines():
        h,name=line.split()
        if name.startswith('tools/'):
            p=d.parent/'usb-supply-20261219'/name
            need(build.digest(p)==h and not p.is_symlink(),p)
            parts[name]=p
    need(len(parts)==11,'toolchain')
    return parts
def scripts():
    need(build.digest(Path(build.__file__))=='0bd54366aa8d73c24ac0370e67fd4739ba67f343392ff4f7c5e26f2ccdff0545','builder')
    build.names=['rate-test']
    ext,inner=build.scripts()
    inner=inner.replace('size=448m','size=288m').replace(' rm "$r/in.cpio"', ' rm "$r/in.cpio"\n sleep 0.5')
    need('size=288m' in inner and 'sleep 0.5' in inner and 'taskset -c 0 nice -n 19' in ext,'limits')
    return ext,inner
def run(d,slot,binding):
    cmd=build.transport(binding)
    with Path(build.__file__).open('rb') as lock:
        fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        parts=fixed(d)
        payload=inputs(d)
        ext,inner=scripts()
        out=d/slot;out.mkdir()
        for n,b in payload.items():
            path=out/n;path.write_bytes(b);parts['source/'+n]=path
        build.submit(cmd,out,parts,ext,inner,here/'compile.sh')
if __name__=='__main__':
    os.umask(0o077)
    d=Path(sys.argv[2]).resolve()
    need(d.name=='display-rates-20261219' and os.getuid()!=0,'workspace')
    need(json.loads(json.dumps(evidence(d)))==json.loads((d/'panel.json').read_text()),'panel facts')
    if sys.argv[1]=='--check':
        _,changed=driver(d)
        print(json.dumps({'modified':changed,'reverse_matches_baseline':True,'patch':H,
             'host_provenance_exclusions':host(d),'sources':{k:sha(v) for k,v in inputs(d).items()}},sort_keys=True,indent=2))
    else:
        need(len(sys.argv)==5 and sys.argv[1]=='--model' and re.fullmatch(r'run[0-9]+',sys.argv[3]),'--model DIR runN binding')
        run(d,sys.argv[3],Path(sys.argv[4]))
