#!/usr/bin/env python3
"""Historical GPIO TE + HWC2 corroboration and renewed source review. Never wake the panel."""
from native import *
from board import BOOT
def once(text,pattern):
    rows=re.findall(pattern,text,re.M)
    need(len(rows)==1,pattern)
    return rows[0]
def sample(logs):
    run,b=once(logs['boot/status.log'],r'^marble_halium_phone_stage=handoff\|id=([0-9a-f]{16})\|boot_id=([-0-9a-f]{36})\|root=switch-root\|sha256=[0-9a-f]{64}$')
    display=logs['display-halium.log']
    r,t,pid=once(display,r'^marble_physical_display_pipeline=ready\|run=([0-9a-f]+)\|boot_id=([0-9a-f-]+)\|panel=card1-DSI-1\|mode=1080x2400\|lipstick_pid=([0-9]+)\|renderer=halium-hwc2$')
    need((r,t)==(run,b) and b!=BOOT,'historical handoff')
    ns=int(once(display,r'^marble_halium_hwc2=ready\|display=0\|mode=1080x2400\|vsync_ns=([0-9]+)$'))
    lines=logs['panel-gpio86-te.log'].splitlines()
    need(len(lines)==4 and re.fullmatch('/run/marble-panel-te[.][^/]+/probe: OK',lines[0]),'TE probe')
    need(re.fullmatch(r'marble_panel_backlight\|power=0\|requested=[1-9]\d*',lines[1]),'power')
    counts,interval=map(int,once(lines[2],r'^marble_panel_te=measured\|gpio=86\|interval_ms=2000\|rising_edges=(\d+)\|mean_interval_us=(\d+)\|display=on$'))
    settling=int(once(lines[3],r'^marble_panel_te=measured\|gpio=86\|interval_ms=2000\|rising_edges=0\|settling_edges=([01])\|display=off$'))
    need(ns==8333333 and abs(interval*1000-ns)*100<ns and 239<=counts<=241,'TE interval')
    return {'historical_boot':b,'run':r,'lipstick_pid':int(pid),'nominal_ns':ns,'edges_2s':counts,
            'measured_us':interval,'settling_edges':settling,'off_edges_after_settling':0}
def history(d):
    pins=check(here/'te-history.sha256','a7e0669f40b099c7fc7fa43f83654360a6e23e0f82357f44fcb6d9026fc0a0b8').decode()
    groups={}
    for line in pins.splitlines():
        h,rel=line.split()
        group,name=rel.split('/',1)
        groups.setdefault(group,{})[name]=check(d.parent/'strict-halium'/rel,h).decode()
    ok={k:sample(v) for k,v in groups.items()}
    need(len(ok)==len({v['historical_boot'] for v in ok.values()})==11,'independent boots')
    return ok
def display_files(d):
    rows=json.loads(check(d/'host.json',HOSTPIN))
    with tempfile.TemporaryDirectory(prefix='marble-host-') as tmp:
        root=Path(tmp)
        for key,h in rows.items():
            f=root/key; f.parent.mkdir(exist_ok=True,parents=True)
            f.write_bytes(check(d/'host'/key,h))
        used=[]
        for name,raw in patches(d):
            affected={s.decode() for s in re.findall(rb'^\+\+\+ b/(\S+)',raw,re.M)} & set(rows)
            if affected:
                apply(root,raw,sorted(affected))
                used.append((name,raw,sorted(affected)))
        new=snapshot(root)
        need(sorted(k for k in rows if rows[k]!=new[k])==host(d) and len(used)==7,'DPU files')
        crtc=(root/EXTRA/'dpu_crtc.c').read_text()
        video=(root/EXTRA/'dpu_encoder_phys_vid.c').read_text()
        need('dpu_crtc_mode_valid(' in crtc and 'drm_mode_validate_size(mode,' in crtc and '4096);' in crtc,'CRTC limit')
        need('timing->height = mode->vdisplay;' in video and 'timing->v_front_porch = mode->vsync_start - mode->vdisplay;' in video,'blanking')
        core=check(d/'baseline'/BASE/'drm_modes.c',json.loads(check(d/'pristine.json',PIN))[BASE+'drm_modes.c']).decode()
        need('mode->vdisplay > maxY' in core,'height limit')
        for _,raw,paths in reversed(used):apply(root,raw,paths,True)
        need(snapshot(root)==rows,'undo host patches')
        return {'dpu_patches':[n for n,b,a in used],'after':new,'reversed_files':len(rows)}
if __name__=='__main__':
    d=Path(sys.argv[1]).resolve()
    print(json.dumps({'prior':history(d),'display_files':display_files(d),
      'current_physical_sample':False,'binding':'TE log by original run directory, boot identity from handoff and display logs'},indent=2,sort_keys=True))
