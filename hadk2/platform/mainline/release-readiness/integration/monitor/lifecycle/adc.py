#!/usr/bin/env python3
"""Derive an IIO-only device-tree overlay from the two pinned Marble trees.
No threshold engine, charging policy, boot package or live sysfs is modified.
"""
from pathlib import Path
import runpy,hashlib,struct,json,sys,subprocess,tempfile,tarfile,re,os
here=Path(__file__).resolve().parent
main=here.parents[3]
read_fdt=runpy.run_path(str(main/'build-fit-ram-boot.py'))['fit_properties']
root='/soc@0/spmi@c400000'
adc=root+'/pmic@0/adc@3100'
tm=root+'/pmic@0/adc-tm@3400'
SID={1:'pm8350',3:'pm8350b',4:'pmr735a'}
# Zone names and raw channel names differ in the original device trees.
table={
  0x144:('cpu_therm','pm8350_msm_therm'),
  0x145:('flash_therm','pm8350_cam_flash_therm'),
  0x146:('quiet_therm','pm8350_hot_pocket_therm'),
  0x347:('conn_therm','pm8350b_rear_tof_therm'),
  0x34d:('charger_therm0','pm8350_wide_rfc_therm'),
  0x44a:('pa_therm0','pm8350b_usb_conn_therm'),
  0x44b:('pa_therm1','pm8350b_wl_chg_therm'),
  0x44c:('wifi_therm','pmk8350_xo_therm')}
def check(ok,why):
    if not ok:raise ValueError(why)
def sha(b):return hashlib.sha256(b).hexdigest()
def cell(x):return struct.pack('>I',x)
def word(s):return s.encode()+b'\0'
def tree(blob):return {name:bytes(v) for name,v in read_fdt(blob).items()}
def read(file,want):
    raw=file.read_bytes()
    check(sha(raw)==want,file.name)
    return raw
def direct(t,prefix):
    return {k[len(prefix)+1:]:v for k,v in t.items() if k.startswith(prefix+'/') and '/' not in k[len(prefix)+1:]}
def source(t,board):
    check(t['/model']==word('Marble based on Qualcomm Technologies, Inc SM7475'),'device')
    nodes=[k[:-8] for k in t if k.endswith('/adc_tm@3400/phandle') and not k.startswith('/__')]
    check(len(nodes)==1,'thermal controller')
    provider=nodes[0];spec=t[provider+'/phandle']
    check(len(spec)==4 and spec!=cell(0),'phandle')
    supply=provider.rsplit('/',1)[0]+'/vadc@3100'
    check((t.get('/xiaomi,miboard-id')==cell(15)+cell(0)) if board else t.get('/model') is not None,'board id')
    result={}
    for k,v in t.items():
        if not k.endswith('/thermal-sensors') or k.startswith('/__') or not v.startswith(spec):continue
        check(len(v)==8,'specifier')
        reg=int.from_bytes(v[4:],'big')
        check(reg in table and reg not in result,'zone reg')
        zone,channel=table[reg]
        check(k.split('/')[-2]==zone,zone)
        expected={'reg':cell(reg),'qcom,ratiometric':b'','qcom,hw-settle-time':cell(200)}
        check(direct(t,provider+'/'+channel)==expected,'tmon '+channel)
        expected.update({'label':word(channel),'qcom,pre-scaling':cell(1)+cell(1)})
        check(direct(t,supply+'/'+channel)==expected,'vadc '+channel)
        sid=reg>>8
        check(any(key.endswith('/qcom,'+SID[sid]+'@'+str(sid)+'/compatible') for key in t),'pmic routing')
        result[reg]=expected
    check(result.keys()==table.keys(),'missing zone')
    return result

def overlay(channels):
    # Standard flattened device tree. Emit data only, without a kernel build.
    strings=bytearray();data=bytearray();offsets={}
    def pad(b):return b+bytes(-len(b)%4)
    def node(name):data.extend(cell(1)+pad(word(name)))
    def end():data.extend(cell(2))
    def prop(key,value):
        if key not in offsets:
            offsets[key]=len(strings)
            strings.extend(word(key))
        data.extend(cell(3)+cell(len(value))+cell(offsets[key])+pad(value))
    node('');node('fragment@0');prop('target-path',word(adc));node('__overlay__')
    for reg,values in sorted(channels.items()):
        node('channel@'+format(reg,'x'))
        for k,v in values.items():prop(k,v)
        end()
    end();end();end();data.extend(cell(9))
    pos=40+16
    return struct.pack('>10I',0xd00dfeed,pos+len(data)+len(strings),pos,pos+len(data),40,17,16,0,len(strings),len(data))+bytes(16)+data+strings

def validate(before,after,channels):
    check(len(before)==4530 and before[adc+'/compatible']==word('qcom,spmi-adc7') and
          before[tm+'/status']==word('disabled'),'target hardware')
    for sid,pmic in SID.items():
        check(word('qcom,'+pmic) in before[root+'/pmic@'+str(sid)+'/compatible'],'SID')
    existing={v for k,v in before.items() if k.startswith(adc+'/channel@') and k.endswith('/reg')}
    check(existing==set(map(cell,[3,0x103,0x303,0x403])),'die channels')
    expected={adc+'/channel@'+format(n,'x')+'/'+k:v for n,row in channels.items() for k,v in row.items()}
    check(not before.keys()&expected.keys() and len(expected)==40,'unexpected overlap')
    check(before|expected==after,'additional or missing change')
    labels=[v for k,v in after.items() if k.startswith(adc+'/channel@') and k.endswith('/label')]
    check(len(set(labels))==len(labels)==12,'labels')
    return len(expected)
def driver(w):
    base=w/'kernel-power-20261219'
    cfg=read(base/'release-tree/metadata/.config','ed26da2838e7cbacb8fc37a3fe5da31bf1a351940308f714fd42148eb437cece')
    check(all(f'CONFIG_{key}={val}\n'.encode() in cfg for key,val in [('IIO','y'),('QCOM_SPMI_ADC5','m'),('QCOM_VADC_COMMON','m')]),'Kconfig')
    names={'qcom-spmi-adc5':'23bdbabf60d1e5018f3c557f4aab753b4e1b49ff7e17b30828345406cd9b0f68',
           'qcom-vadc-common':'c5bc40c339b48f3eec43a6a7f6f724bb521577b9e4cb39663ffbede67a7110de'}
    with tarfile.open(base/'release-tree.tar','r:') as t:
        for name,pin in names.items():
            key='release-tree/lib/modules/7.2.8-marble-hadk2/kernel/drivers/iio/adc/'+name+'.ko'
            member=t.getmember(key)
            check(member.isreg() and member.size<100000,'module')
            blob=t.extractfile(member).read()
            check(sha(blob)==pin and b'vermagic=7.2.8-marble-hadk2 ' in blob and b'qcom_adc5_hw_scale' in blob,name)
            if name=='qcom-spmi-adc5':
                for c in list(range(1,5)):
                    for fmt in ('amux_thm%d_pu2','gpio%d_pu2'):
                        check(word(fmt%c) in blob,fmt%c)
                for marker in ('qcom,spmi-adc7','qcom,ratiometric','qcom,hw-settle-time','qcom,pre-scaling','no channels defined'):
                    check(marker.encode() in blob,marker)
            else:check(b'adcmap7_100k' in blob,'ADC7 conversion table')
    return names

def derive(d,save):
    w=d.parent
    a=w.parent/'marble-halium/stock-verified/dtbo.img'
    raw=read(a,'db0337c910ab252b5b0140099732a7b0460c3045eae528f14e781f33b8028f0d')
    magic,total,_,size,count,off,_,_=struct.unpack_from('>8I',raw)
    check(magic==0xd7b7ab1e and count==38 and total<=len(raw),'dtbo directory')
    n,addr=struct.unpack_from('>2I',raw,off+13*size)
    f=raw[addr:addr+n]
    check(sha(f)=='174abf81e1975730b4f7c96370a4d1c6fbacf666644ec97ccdf16bba639dbca2','marble overlay')
    t=tree(f)
    orig=source(t,True)
    other=source(tree(read(w.parent/'marble/lineage-live-marble.dtb','a026a4e7f8f617f7f6d7ce1bafb2e1e2a71817525df6853b4bce0a654e32bb28')),False)
    check(orig==other,'boards differ')
    init=w/'hadk-after11-20261218/adc/offline-only.dtb'
    raw=read(init,'3647d16f5b026c2c6058fd3adfc144d9e857e80e7aea5afd6c5cfd9175bc93cb')
    check(sha(raw)==json.loads((w/'usb-lab-20261219-rollback/p4/report.json').read_text())['dt'],'board and transport disagree')
    before=tree(raw)
    plain=overlay(orig)
    with tempfile.TemporaryDirectory() as td:
        work=Path(td)
        ov=work/'channels.dtbo';ov.write_bytes(plain)
        out=work/'candidate.dtb'
        subprocess.run(['fdtoverlay','-i',init,'-o',out,ov],check=True,timeout=5)
        combined=out.read_bytes()
        after=tree(combined)
        delta=validate(before,after,orig)
        # Verify the merged values independently of the in-process parser.
        for reg,row in orig.items():
            path=adc+'/channel@'+format(reg,'x')
            values=subprocess.check_output(['fdtget','-t','x',out,path,'reg',path,'qcom,hw-settle-time',path,'qcom,pre-scaling'],text=True,timeout=3)
            check(values.splitlines()==[format(reg,'x'),'c8','1 1'],path)
            text=subprocess.check_output(['fdtget','-t','s',out,path,'label'],text=True,timeout=3)
            check(text.strip()==table[reg][1],path)
    negative=0
    for key,value in [(adc+'/channel@146/reg',cell(0x246)),(adc+'/channel@44b/qcom,hw-settle-time',cell(100)),
                     (adc+'/channel@44c/label',word('surface')),(tm+'/status',word('okay')),
                     (adc+'/channel@347/qcom,ratiometric',None),('/chosen/test',b'bad')]:
        altered=dict(after)
        if value is None:del altered[key]
        else:altered[key]=value
        try:validate(before,altered,orig)
        except ValueError:negative+=1
        else:raise ValueError(key)
    check(negative==6,'negative checks')
    log=(d/'adc-labels-20261219-060817.log').read_text()
    snapshot=(d/'thermal-paths-20261219-060605.log').read_text()
    for s in (log,snapshot):
        check(s.startswith('boot=717ffe79-92d6-44ea-80ed-e52a7fd3abc7\nkernel=7.2.8\n') and
              s.endswith('end=717ffe79-92d6-44ea-80ed-e52a7fd3abc7\n'),'phone')
    check('platform=c400000.spmi:pmic@0:adc@3100|driver=unbound' in log and
          'device_tree=adc@3100|compat=qcom,spmi-adc7 |status=default|channels=0' in log and
          'device_tree=adc-tm@3400|compat=qcom,spmi-adc-tm5-gen2 |status=disabled|channels=0' in log,'active tree')
    check('loaded=qcom_spmi_adc5' in log and 'loaded=qcom_vadc_common' in log,'driver state')
    check(snapshot.count('\nzone=')==38 and snapshot.count('\nhwmon=')==42 and '\niio=' not in snapshot,'thermal inventory')
    refs=next(k.split()[1:] for k in log.splitlines() if k.startswith('reference=sensors'))
    check(len(refs)==7 and set(refs)-{z for z,n in table.values()}=={'battery'},'thermal inputs')
    coverage=driver(w)
    for name,b in [('sensors-only.dtbo',plain),('offline-12-inputs.dtb',combined)]:
        if save:
            with (d/name).open('xb') as stream:stream.write(b)
        else:check((d/name).read_bytes()==b,'changed output '+name)
    return dict(source_thermal_sensors=refs,source_board_index=13,matched_trees=2,
                active_module_loaded=True,active_platform_bound=False,active_channels=0,active_hwmon=42,active_zones=38,
                drivers=coverage,adc_tm_changed=False,thresholds_changed=False,policy_changed=False,base_properties=len(before),
                retained_die_channels=4,new_iio_inputs=8,properties_appended=delta,changed_original_properties=0,
                candidate_board_sha256=sha(combined),overlay_sha256=sha(plain),board_bytes=len(combined),
                input_map=[dict(reg=hex(reg),source_zone=zone,label=name,spmi_sid=reg>>8,pmic=SID[reg>>8]) for reg,(zone,name) in table.items()],
                negative_checks=negative,raw_channel_placement_calibrated=False,surface_confirmed=False,hardware_run=False,
                fit_rebuilt=False,installed=False)
if __name__=='__main__':
    os.umask(0o077)
    check(sys.argv[2:] in ([],['--write']),'use [--write]')
    print(json.dumps(derive(Path(sys.argv[1]).resolve(),len(sys.argv)==3),indent=2,sort_keys=True))

