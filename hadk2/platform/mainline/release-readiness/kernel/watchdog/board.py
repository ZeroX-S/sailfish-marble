#!/usr/bin/env python3
"""Read selected, pinned FDT slices. Do not print unrelated runtime properties."""
from derive import *
import struct,runpy
BOOT='717ffe79-92d6-44ea-80ed-e52a7fd3abc7'
PROBES={
 'board-wdt-20261219-094908.log':'84a046ecdf6a9d4248789cb3e0167cc185c8d02a701f4e3cac02d15166360809',
 'board-wdt3-20261219-095904.log':'8a61f0f94c65dd7d71cce562149fb001b1b51194d0ac0f2d49debb19eea67cf9'}
OWNER='watchdog-owner-20261219-101137.log'
DSME='1d50b339b3d4e621eaafc9edb384f48e90213dcc4f5df084e89a0dbd82e310c5'
def one(text,pattern):
    matches=re.findall(pattern,text,re.M)
    need(len(matches)==1,pattern)
    return matches[0]
def exact(text,*rows):
    data=text.splitlines()
    for row in rows:need(data.count(row)==1,row)
def trees(w):
    fit=runpy.run_path(str(here.parents[2]/'build-fit-ram-boot.py'))['fit_properties']
    v=w.parent/'marble-halium/stock-verified'
    with (v/'vendor_boot.img').open('rb') as f:
        h=f.read(2128)
        need(h[:8]==b'VNDRBOOT' and struct.unpack_from('<II',h,8)==(4,4096),'vendor boot')
        rd,=struct.unpack_from('<I',h,24)
        length,=struct.unpack_from('<I',h,2100)
        need((rd,length)==(21976040,5725373),'dtb layout')
        f.seek(4096+((rd+4095)//4096)*4096)
        raw=f.read(length)
    need(sha(raw)=='ee6a79463b7a46553076cdeb0e8e64ba2bfcf2783ff3dfb24b13a877f9830b6c','vendor DTBs')
    i=0;blocks=[]
    while i<len(raw):
        magic,size=struct.unpack_from('>II',raw,i)
        need(magic==0xd00dfeed and 0<size<=len(raw)-i,'DTB size')
        blocks.append(raw[i:i+size]);i+=size
    need(len(blocks)==12 and sha(blocks[6])=='bfd6985efd62c2382571c02eed6783d6e6a9f75e2cc90f26b5081e6e4f3d5c15','Ukee')
    with (v/'dtbo.img').open('rb') as f:
        magic,total,hsize,esize,n,offset,_,_=struct.unpack('>8I',f.read(32))
        need(magic==0xd7b7ab1e and n==38 and 0<esize<=256 and offset<=total,'overlay directory')
        f.seek(offset+13*esize)
        size,start=struct.unpack('>II',f.read(8))
        need(start+size<=total and 0<size<2000000,'overlay bounds')
        f.seek(start)
        overlay=f.read(size)
    need(sha(overlay)=='174abf81e1975730b4f7c96370a4d1c6fbacf666644ec97ccdf16bba639dbca2','Marble overlay')
    runtime=verified(w.parent/'marble/lineage-live-marble.dtb','a026a4e7f8f617f7f6d7ce1bafb2e1e2a71817525df6853b4bce0a654e32bb28')
    candidate=verified(w/'kernel-power-20261219/release-tree/metadata/sm8475-xiaomi-marble.dtb','46a26466cec57c8f1b20b705adfcdc5521fb5856513eebaa96214f7239ce9c5a')
    parsed=[fit(raw) for raw in (blocks[6],overlay,runtime,candidate)]
    need(struct.unpack('>II',parsed[0]['/qcom,msm-id'])==(591,65536),'SoC ID')
    need(all(b'Marble' in bytes(p['/model']) for p in parsed[1:]),'model')
    roles={}
    for label,props in zip(('vendor_base','board_overlay','lineage_runtime','hadk2'),parsed):
        found=sorted({x.decode() for k,v in props.items() if k.endswith('/compatible')
                      for x in bytes(v).split(b'\x00') if re.search(rb'watchdog|wdt',x)})
        need(found==(['qcom,gh-watchdog'] if label=='lineage_runtime' else []),label)
        roles[label]=found
    need(parsed[2]['/hypervisor/qcom,gh-watchdog/compatible']==b'qcom,gh-watchdog\x00','runtime path')
    return roles
def read_phone(s):
    exact(s,'boot='+BOOT+'|kernel=7.2.8|os=5.3.0.26|soc=591',
        'tree=qcom,ukee-mtp,qcom,ukee,qcom,mtp,xiaomi,marble,qcom,sm7475,qcom,sm8475,|psci=smc',
        'compatible_files=316','examined=316','platform=firmware:scm|driver=qcom_scm',
        'members=/sys/hypervisor|','members=/sys/class/watchdog|','module=gunyah_wdt|absent',
        'module=qcom_wdt|absent','module=pm8916_wdt|absent','module=watchdog|present',
        'module=qcom_scm|present','CONFIG_HAVE_ARM_SMCCC_DISCOVERY=y','CONFIG_QCOM_SCM=y',
        '# CONFIG_GUNYAH_WATCHDOG is not set','# CONFIG_WATCHDOG_NOWAYOUT is not set',
        'CONFIG_QCOM_WDT=m','CONFIG_PM8916_WATCHDOG=m','dsme=327|start=295','MainPID=327',
        'dsme-0.84.9-1.13.2.jolla.aarch64','adaptation-marble-native-aw88263s-0.1-11.aarch64',
        DSME+'  /usr/sbin/dsme','ActiveState=active','NRestarts=0','RuntimeWatchdogUSec=0',
        'registered_total=0','end='+BOOT+'|dsme=327',*[f'owner={i}|watchdog_fds=0' for i in (1,327,328)],
        *['DeviceAllow=/dev/'+dev+' rw' for dev in ('watchdog','watchdog0','watchdog1','twl4030_wdt')])
    fdt=re.findall(r'^candidate=([^\n]+)$',s,re.M)
    need(len(fdt)==3 and not any(re.search('watchdog|wdt|gunyah',x) for x in fdt),'DT')
    need(not re.search('^platform=.*(wdt|gunyah|watchdog)',s,re.M),'Gunyah registered')
    first,last=one(s,r'^kernel_first=([\d.]+)\|last=([\d.]+)\|gunyah=0\|smccc=0\|registration_errors=0$')
    need(float(last)>float(first)>0.5,'incomplete retained journal')
    return float(one(s,r'^time=\S+\|up=([\d.]+)$'))
def historical(base):
    # Whitelist just the model and init line. Historical kernel logs also
    # contain unrelated device metadata and must not be published.
    evidence=[
        ('systemd-android-witness-6cce17705c861511','fc80142fc783109250ebcb02bb09af1696dfaa4523b3dfd692b4855466bf9ebc',
        'f4ec83c8bbce8ef66b5a77088c35fecb08fd3bf4dbdfd3f74ab4ac46d4756f07'),
        ('compact-systemd-0d5e9da38d640504','ddd5b75b3c9154c2abb9bcbb1eaf6f9121f794b6b1b6b5a936fd195c32cb4f4a',
        'cd48277814eab540dc2594cdb83dcb5a1c22f7fbef707c970f4e268dc238f7f4')]
    out=[]
    previous=None
    for name,record,log in evidence:
        directory=base/name
        device=verified(directory/'device.log',record).decode()
        text=re.sub(r'\x1b\[[0-9;]*m','',verified(directory/'kernel-after-android.log',log).decode(errors='replace'))
        before=one(device,r'^source_boot_id=([0-9a-f-]{36})$')
        boot=one(device,r'^lineage_boot_id=([0-9a-f-]{36})\|slot=b\|boot_completed=1$')
        need(boot!=before and boot!=BOOT and previous in (None,before),'distinct restored Lineage boots')
        exact(device,'fastboot_product=marble|slot=b|unlocked=yes','temporary_boot=blocked|reason=Sailfish witness unavailable after Android init|lineage_restored=yes')
        need('Machine model: Marble based on Qualcomm Technologies, Inc SM7475' in text and
             'Linux version 5.10.240-gki-g7c16c16e527d ' in text,'Android kernel')
        stamp=one(text,r'^\[\s*([0-9.]+)\] gh-watchdog hypervisor:qcom,gh-watchdog: QCOM Apps Watchdog Initialized$')
        out.append({'folder':name,'boot':boot,'kernel':'5.10.240-gki-g7c16c16e527d','initialized_s':float(stamp),
                    'lineage_restored':True,'sailfish_witness':False,'device_log_sha256':record,'kernel_log_sha256':log})
        previous=boot
    return out
def audit(d):
    phone=[verified(d/k,v).decode() for k,v in PROBES.items()]
    times=[read_phone(s) for s in phone]
    need(times[1]-times[0]>500,'duplicate measurement')
    exact(phone[1],'discovery=not-exposed')
    s=verified(d/OWNER,'c4c39524e5334a93e0d635086dcf05e7bd4ded0ec511380c034d40679f4b5669').decode()
    exact(s,'boot='+BOOT+'|kernel=7.2.8','scratch=absent','dsme=327|start=295',
        DSME+'  /usr/sbin/dsme',DSME+'  /proc/327/exe','end='+BOOT+'|dsme=327','suspended=0|failed=0',
        'rpm=dsme-0.84.9-1.13.2.jolla.aarch64|91f953bfbc182ebac9df137d6c7d64f6428d39ff',
        'retained=5|first=43.954250|no_files=0|disabled=0|period_fail=0|kick_fail=0|watchdog_lines=0',
        'audio11=preserved|top_legacy=Y|tdm_endpoint=2|pulse=14539|lipstick=14607')
    need('dsme_package_diff' not in s and len(set(re.findall(r'^([a-z0-9.-]+\.ko): OK$',s,re.M)))==6,'production')
    exact(s,'a955a7996a6ef77a789dde3168d3291d8d8c1593988e47d020ec039e712c264e  /lib/modules/7.2.8/kernel/drivers/watchdog/qcom-wdt.ko',
        '9671854f989d66ae9915444b76397533b217e7acc267b77593b09e7b76fe7c2d  /lib/modules/7.2.8/kernel/drivers/watchdog/pm8916_wdt.ko')
    aliases=re.findall(r'^alias .*$',s,re.M)
    candidate=d.parent/'kernel-power-20261219/release-tree'
    table=verified(candidate/'lib/modules/7.2.8-marble-hadk2/modules.alias','b6b9ce4b837a6b5a2ba0445d87b637aa1417741d08c949272ff3a45371bdbeeb').decode()
    need(len(aliases)==10 and aliases==re.findall(r'^alias .+ (?:pm8916_wdt|qcom_wdt|gunyah_wdt)$',table,re.M),'alias set')
    cfg=verified(candidate/'metadata/.config','ed26da2838e7cbacb8fc37a3fe5da31bf1a351940308f714fd42148eb437cece').decode()
    exact(cfg,'CONFIG_QCOM_SCM=y','CONFIG_HAVE_ARM_SMCCC_DISCOVERY=y','# CONFIG_GUNYAH_WATCHDOG is not set',
          'CONFIG_QCOM_WDT=m','CONFIG_PM8916_WATCHDOG=m','# CONFIG_WATCHDOG_NOWAYOUT is not set')
    return dict(boot=BOOT,prior_android=historical(d.parent.parent/"marble"),live_probes=len(times),observed_uptimes_s=times,matched_compatibles=316,models=trees(d.parent),
        known_alternative_wdt_node=False,scm_bound=True,registered_devices=0,installed_driver_files=['qcom-wdt.ko','pm8916_wdt.ko'],
        loaded_driver_modules=[],dsme_fds=0,dsme_early_log_available=False,runtime_uid_known=False,
        physical_suspend=False,watchdog_armed=False,dsme_real_kick=False,hardware_pass=False,audio_candidate=11)
if __name__=='__main__':print(json.dumps(audit(Path(sys.argv[1]).resolve()),indent=2,sort_keys=True))
