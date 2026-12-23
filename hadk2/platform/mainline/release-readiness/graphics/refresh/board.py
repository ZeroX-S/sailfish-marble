#!/usr/bin/env python3
"""Derive timings from the two original panel descriptions. No boot image output."""
from inputs import *
import runpy,struct
from fractions import Fraction
fitapi=runpy.run_path(str(main/'build-fit-ram-boot.py'))
fit=fitapi['fit_properties']
NODE=fitapi['PANEL_NODE']
KEY='xiaomi,marble-full-modeset-rates'
BOOT='717ffe79-92d6-44ea-80ed-e52a7fd3abc7'
LIVE='refresh-live-20261219-112200.log'
FIELDS=['panel-width','h-front-porch','h-pulse-width','h-back-porch','panel-height','v-front-porch','v-pulse-width','v-back-porch','panel-framerate']
def packet_table(b):
    rows=[]
    while b:
        need(len(b)>=7,'packet header')
        typ,last,vc,flags,delay,size=struct.unpack('>5BH',b[:7])
        need(typ==0x39 and last==vc==0 and flags in (0x40,0) and 0<size<=len(b)-7,'stock LP packet')
        rows.append((delay,b[7:7+size]))
        b=b[7+size:]
    need(len(rows)==26 and [x for _,x in rows if x[0]==0x6c]==[b'\x6c\x02'],'LP defaults')
    return rows
def parse_panel(raw,kind):
    src=fit(raw)
    nodes=[k.rsplit('/',1)[0] for k,v in src.items() if k.endswith('/qcom,mdss-dsi-panel-name')
           and bytes(v)==b'xiaomi 36 0d 0b video mode dsc dsi panel\0']
    prefix={'vendor':'/fragment@72/__overlay__','lineage':'/soc/qcom,mdss_mdp@ae00000'}[kind]
    need(nodes==[prefix+'/qcom,mdss_dsi_m16t_36_0d_0b_dsc_vid'],'selected panel')
    path=nodes[0]+'/'
    def get(k):return bytes(src[path+k])
    need(get('qcom,mdss-dsi-panel-type')==b'dsi_video_mode\0' and
         get('qcom,mdss-dsi-pan-fps-update')==b'dfps_immediate_porch_mode_vfp\0','VFP')
    rates=[x[0] for x in struct.iter_unpack('>I',get('qcom,dsi-supported-dfps-list'))]
    need(rates==[60,120,90]+([30] if kind=='vendor' else []),'rates')
    path+='qcom,mdss-dsi-display-timings/timing@0/'
    def num(k):return struct.unpack('>I',get(k))[0]
    timing=[num('qcom,mdss-dsi-'+k) for k in FIELDS]
    need(timing==[1080,48,4,64,2400,16,4,12,120],'native timing')
    need(get('qcom,compression-mode')==b'dsc\0' and [num('qcom,mdss-dsc-'+v) for v in
        ('slice-width','slice-height','slice-per-pkt','bit-per-component','bit-per-pixel')]==[540,20,2,10,8],'DSC')
    cmd={}
    for k in src:
        if not k.startswith(path):continue
        m=re.fullmatch(r'mi,mdss-dsi-fps-(\d+)-gamma-command',k[len(path):])
        if m:
            need(bytes(src[k+'-state'])==b'dsi_hs_mode\0','gamma mode')
            cmd[int(m[1])]=bytes(src[k]).hex()
    need(cmd=={60:'390000100000026c00',90:'390000100000026c01',120:'390000100000026c02'},'HS commands')
    need(get('qcom,mdss-dsi-on-command-state')==b'dsi_lp_mode\0','on state')
    return rates,timing,cmd,packet_table(get('qcom,mdss-dsi-on-command'))
def original(w):
    with (w.parent/'marble-halium/stock-verified/dtbo.img').open('rb') as f:
        magic,total,hsize,esize,n,offset,_,_=struct.unpack('>8I',f.read(32))
        need(magic==0xd7b7ab1e and n==38 and 8<=esize<=256 and offset+14*esize<=total,'directory')
        f.seek(offset+13*esize)
        size,start=struct.unpack('>II',f.read(8))
        need(start+size<=total and 0<size<2000000,'bounds')
        f.seek(start)
        raw=f.read(size)
    need(sha(raw)=='174abf81e1975730b4f7c96370a4d1c6fbacf666644ec97ccdf16bba639dbca2','stock overlay')
    other=check(w.parent/'marble/lineage-live-marble.dtb','a026a4e7f8f617f7f6d7ce1bafb2e1e2a71817525df6853b4bce0a654e32bb28')
    a=parse_panel(raw,'vendor')
    b=parse_panel(other,'lineage')
    need(a[1:]==b[1:],'selected panel commands and timing')
    return a,b[0]
def inspect_dt(w):
    dt=check(w/'kernel-power-20261219/release-tree/metadata/sm8475-xiaomi-marble.dtb',
             '46a26466cec57c8f1b20b705adfcdc5521fb5856513eebaa96214f7239ce9c5a')
    need(bytes(fit(dt)[NODE+'/compatible'])==b'xiaomi,marble-m16t-36-02-0a\0','base tree')
    img=w/'early-log-20261219/bundle1/offline-only.fit.bin'
    need(img.stat().st_size==33557032,'FIT')
    data=check(img,'d9df7bdfbc99bc46d717ea374985c4805862ffa3833ac5f2d64eb7b24df554ce')
    b=bytes(fit(data)['/images/fdt/data'])
    del data
    need(sha(b)=='50749bf65d95789b75759ab6bd720d7b8aba8cbaebe0f6d26ba3b460526595e1','paired tree')
    fitapi['verify_panel_0b_device_tree'](b)
    old=fit(b)
    prop=NODE+'/'+KEY
    need(b'xiaomi,marble' in bytes(old['/compatible']).split(b'\0') and prop not in old,'board')
    need(NODE+'/phandle' not in old and not any(k.endswith('/panel') for k in old),'no panel phandle')
    result=[]
    with tempfile.TemporaryDirectory(prefix='marble-panel-') as tmp:
        f=Path(tmp)/'test.dtb'
        for n in range(2):
            f.write_bytes(b)
            run=lambda *opts: subprocess.run(['fdtput',*opts],check=True,timeout=5)
            run(str(f),NODE,KEY)
            out=f.read_bytes()
            fitapi['verify_panel_0b_device_tree'](out)
            need(fit(out)==dict(old,**{prop:b''}),'opt-in tree')
            run('-d',str(f),NODE,KEY)
            back=f.read_bytes()
            need(fit(back)==old,'opt-out property set')
            result.append([sha(out),sha(back)])
    need(result[0]==result[1],'reproduction')
    return {'original_0b':sha(b),'added_boolean':prop,'test_only':result[0][0],
            'removed':result[0][1],'returned_properties':len(old),'byte_identical_after_remove':sha(b)==result[0][1],
            'retained_output_dtb':False,'opt_in_in_archived_image':False}
def evidence(d):
    w=d.parent
    facts=check(d/LIVE,'11c1b593f275ec12a4fdc0fde0c6d5cc4f835e214718d84fc0b79d6ac58aa473').decode()
    need(facts.startswith('boot='+BOOT+'|kernel=7.2.8|os=5.3.0.26\n') and facts.endswith('end='+BOOT+'\n')
        and 'panel=xiaomi,marble-m16t-36-0d-0b,' in facts and 'dpms=Off' in facts
        and re.findall('^mode=(.+)$',facts,re.M)==['1080x2400'],'live link')
    need(facts.count('mode: "1080x2400": 120 349040 1080 1128 1132 1196 2400 2416 2420 2432 0x48 0x0')==2
         and facts.count('crtc_\tactive=1')==0,'inactive timing')
    ref=check(w/'strict-halium/m16t-physical-reference/v9-live-panel.log',
        '0e3701a8f0dac0530ff5b9ec4f06db51857cf5f170863219fdc702bdc600b027').decode()
    details=check(w/'strict-halium/r23-physical-20261211T052319/v9-drm-display-detail.log',
        'dcff39930fb6a81988a46b27f8a106c26d8b8e3e38055a9647002621e0c2ce84').decode()
    names=re.findall(r'card0-DSI-1\|modes=([^\n]+)',ref)
    caps=lambda k:re.findall(r'marble_drm_capability\|connector=32\|'+k+r'=(.*)',details)
    need(names==caps('mode_name')==['1080x2400x%dvid'%x for x in (60,120,90)] and
         caps('submode_idx')==['0','1','2'] and caps('allowed_mode_switch')==['7']*3 and
         caps('dfps support')==['true'] and caps('dsc_mode')==['1']*3,'V9 metadata')
    (stock,t,cmd,init),runtime=original(w)
    code=check(d/'baseline'/PANEL,'cd22ad4fcdeb6148d982ca451ea8318bd176bbd5e906abe35b74755a6b025d9f').decode()
    actual=[]
    for n,ms,row in re.findall(r'\.length = (\d+), (?:\.delay_ms = (\d+), )?\.data = \{([^}]+)\}',code):
        b=bytes(int(x,16) for x in re.findall(r'0x([0-9a-f]{2})',row))
        need(len(b)==int(n),'packet width')
        actual.append((int(ms or 0),b))
    need(actual==init,'all LP packets')
    h=sum(t[:4]);v=sum(t[4:8]);clock=h*v*t[8]//1000
    need(clock==349040,'clock')
    supported=[]
    for hz in runtime:
        total=Fraction(v*t[8],hz)
        if total.denominator!=1:continue
        front=int(total)-t[4]-t[6]-t[7]
        supported.append({'target':hz,'htotal':h,'vtotal':int(total),'vfp':front,
           'clock_khz':clock,'adjusted_hz':round(clock*1000/h/int(total),6),
           'gamma':cmd[hz][-4:],'send_hs_after_init':hz!=120})
    need([m['target'] for m in supported]==[60,120] and supported[0]['vfp']==2448,'exact integral ratio')
    return {'vendor':stock,'android':runtime,'V9_names':names,'boot_id':BOOT,'screen_active':False,
       'real_switch_observed':False,'current_modes':['1080x2400'],'stock_lp_packets':len(init),'timing':dict(zip(FIELDS,t)),
       'stock_hs_packets':cmd,'planned':supported,'omitted_90_total_lines':str(Fraction(v*t[8],90)),
       'omitted_30_has_gamma':30 in cmd,'tree':inspect_dt(w)}
if __name__=='__main__':
    print(json.dumps(evidence(Path(sys.argv[1]).resolve()),sort_keys=True,indent=2))
