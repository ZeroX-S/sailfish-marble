#!/usr/bin/env python3
"""Prepare a disconnected Halium API 32 startup candidate. No execution.

Only runtime copies of the Android init files specific to this Marble system
are used. Nothing here invokes bootctl, an Android init script or a service.
"""
import base64,hashlib,os,re,subprocess,sys,json
from pathlib import Path

here=Path(__file__).resolve().parent
BOOT='717ffe79-92d6-44ea-80ed-e52a7fd3abc7'
POST='system/bin/on-post-data.sh'
START='vendor/etc/init/android.hardware.boot@1.2-service.rc'
IPA='vendor/etc/init/ipacm.rc'
INIT='system/etc/init/hw/init.rc'
HALIUM='system/etc/init/init.halium.rc'
DISABLED='system/etc/init/init.disabled.rc'
DEDICATED={
 'vendor/etc/init/android.hardware.sensors@2.1-service-multihal.rc':'vendor.sensors-hal-2-1-multihal',
 'vendor/etc/init/android.hardware.gnss-aidl-service-qti.rc':'gnss_service',
 'vendor/etc/init/android.hardware.audio.service_64.rc':'vendor.audio-hal',
 'vendor/etc/init/vendor.qti.camera.provider@2.7-service_64.rc':'vendor.camera-provider-2-7'}
SELECT=(POST,START,IPA,*DEDICATED)
CONF='/run/marble-halium/android.conf'
CODEC='/etc/marble-halium/codec2-software/android.conf'
STAGE='/run/marble-halium/init-policy'
RAW='5416cdfbc893619ca570161c04cbd5e0a58fefef8c06f11beafbd84fd2da7650'
BASE='314e6bcf61478884d1c44b986c2a34cb44cb618abb506b1e5cc0b5f241671982'
PREFIX='90b93493f03c9456ae2cf889304f5466fd599e1ef849d90d65dfa1545f258e25'
CODEC_PIN='08047dfbc7c3ba61fd5856c2f6b019fa55ff2ec047db2b89e5cb82e3aa56ae80'
def need(ok,reason):
    if not ok:raise ValueError(reason)
def sha(raw):return hashlib.sha256(raw).hexdigest()
def old(d):
    raw=(d/'init-files-20261219-082410.log').read_bytes()
    need(sha(raw)==RAW,'capture digest')
    text=raw.decode()
    need(text.startswith('boot='+BOOT+'|init=1445\n') and text.endswith('end='+BOOT+'|init=1445\n'),'capture identity')
    files={};config={}
    for path,meta,h,b in re.findall(r'^rc=([^|]+)\|([^|]+)\|(\w+)\n(.*?)^rc_end=\1$',text,re.M|re.S):
        data=base64.b64decode(''.join(b.split()),validate=True)
        expected='0:2000:755' if path==POST else '0:0:644'
        need(meta==expected+':'+str(len(data)) and sha(data)==h and path not in files,path)
        files[path]=data
    need(set(files)==set(SELECT)|{INIT,HALIUM,DISABLED},'missing rc')
    for path,b in re.findall(r'^config=([^\n]+)\n(.*?)^config_end=\1$',text,re.M|re.S):
        config[path]=base64.b64decode(''.join(b.split()),validate=True)
    need(set(config)=={CONF,CODEC} and sha(config[CONF])==BASE and sha(config[CODEC])==CODEC_PIN,'LXC input')
    need(sha(config[CONF][:2843])==PREFIX and config[CONF][2843:].startswith(('lxc.include = '+CODEC+'\n').encode()),'runtime order')
    return files,config
def lines(blob):
    return [s.strip().split() for s in blob.decode().splitlines() if s.strip() and not s.strip().startswith('#')]
def render(files):
    # Strip only the final donor Android boot-mark request. The vendor script
    # prefix is opaque and must not be run in this test environment.
    orig=files[POST]
    suffix=b'\nif \\\n    grep -qF android.hardware.boot /vendor/manifest.xml || \\\n    grep -qF android.hardware.boot /vendor/etc/vintf/manifest.xml || \\\n    [ -e /vendor/etc/vintf/manifest/android.hardware.boot*.xml ]\nthen\n    bootctl mark-boot-successful\nfi\n'
    need(orig.endswith(suffix) and orig.count(b'bootctl')==1,'post-data tail')
    out={POST:orig[:-len(suffix)]+b'\n# Boot success belongs to the native Sailfish startup and recovery path.\n'}
    # No Android-side slot service or lazy lookup in the SFOS hardware container.
    need(lines(files[START])[0]==['service','vendor.boot-hal-1-2','/vendor/bin/hw/android.hardware.boot@1.2-service'],'service name')
    out[START]=b'# Native slot management only. No Android block devices are mapped here.\n'
    # IPA network data is handled by the host mainline driver. Keep filter
    # materialization for compatibility but avoid the unsupported autostart.
    ipa=files[IPA]
    need(ipa.count(b'\non post-fs\n    start vendor.ipacm\n')==1 and ipa.count(b'    class main\n')==1,'ipacm')
    out[IPA]=ipa.replace(b'\non post-fs\n    start vendor.ipacm\n',b'\n').replace(b'    class main\n',b'    class main\n    disabled\n')
    # Do not let Android class_start or hwservicemanager launch duplicates
    # of the providers owned by SFOS. The service declarations, executables,
    # all ownership, groups and privileges remain as in the donor.
    for path,name in DEDICATED.items():
        text=files[path].decode()
        need(re.findall('^service (\\S+) ',text,re.M)==[name] and text.count('    class hal\n')==1 and
             not any(l[0] in ('disabled','on','import','critical','reboot_on_failure') for l in lines(files[path])),path)
        held=''.join(line for line in text.splitlines(keepends=True) if not line.strip().startswith('interface '))
        out[path]=held.replace('    class hal\n','    class hal\n    disabled\n').encode()
    return out
def validate(base,config,out):
    need(list(out)==list(SELECT),'target list')
    need(all(sha(config[k])==h for k,h in [(CONF,BASE),(CODEC,CODEC_PIN)]),'changed source config')
    need(not lines(out[START]),'Android BootControl still declared')
    need(not any(t in out[POST] for t in (b'bootctl',b'mark-boot-successful')),'slot requester')
    need(out[POST].split(b'\n# Boot success')[0]==base[POST].rsplit(b'\nif \\\n',1)[0],'other post-fs change')
    subprocess.run(['sh','-n'],input=out[POST],check=True,timeout=2)
    for path,name in DEDICATED.items():
        rows=lines(out[path])
        need(rows[0][1]==name and rows.count(['disabled'])==1 and not any(r[0]=='interface' for r in rows),name)
        need([r for r in rows if r!=['disabled']]==[r for r in lines(base[path]) if r[0]!='interface'],'other rule changes')
    need(['disabled'] in lines(out[IPA]) and ['start','vendor.ipacm'] not in lines(out[IPA]) and
         out[IPA].split(b'on post-fs-data')[-1]==base[IPA].split(b'on post-fs-data')[-1],'ipa start')
    need(out==render(base),'exact edits')
    for raw in config.values():
        for row in lines(raw):
            if row[0]=='lxc.mount.entry':
                need(row[3] not in SELECT and not row[3].startswith(('dev/block','dev/kmsg')),row)
            if row[0].endswith('.devices.allow'):need(row[2]!='b','block grant')
    old=lines(base[HALIUM])
    need(['exec','-','root','--','/system/bin/on-post-data.sh'] in old,'post-data trigger')
    mount=''.join(f'lxc.mount.entry = {STAGE}/{k} {k} none bind,ro 0 0\n' for k in out)
    return mount.encode()
def results(d):
    files,conf=old(d)
    revised=render(files)
    mounts=validate(files,conf,revised)
    summary={k:dict(old=sha(files[k]),new=sha(v),mode='755' if k==POST else '644',
        uid=0,gid=2000 if k==POST else 0) for k,v in revised.items()}
    sources=''.join(h['old']+'  '+k+'\n' for k,h in summary.items()).encode()
    checks=''.join(h['new']+'  '+k+'\n' for k,h in summary.items()).encode()
    return revised|{'policy.conf':mounts,'before.sha256':sources,'after.sha256':checks},summary
if __name__=='__main__':
    os.umask(0o077)
    need(len(sys.argv)==3 and sys.argv[1]=='--stage','--stage DIR')
    d=Path(sys.argv[2]).resolve()
    values,records=results(d)
    # An unprivileged, new directory under the evidence tree only.
    need(os.getuid()!=0 and d.name=='android-init-20261219','offline only')
    out=d/'candidate';out.mkdir()
    for name,raw in values.items():
        f=out/name;f.parent.mkdir(parents=True,exist_ok=True)
        with f.open('xb') as fd:fd.write(raw)
    (out/'changes.json').write_text(json.dumps(records,indent=2,sort_keys=True)+'\n')
    print('candidate=staged|targets='+str(len(records))+'|booted=0|production_writes=0')
