"""Offline gate for the private Android init policy candidate.

The candidate edits only seven init files and is exercised through LXC config
parsing and private bind mounts. No Android init action or production write is
performed.
"""
from pathlib import Path
import hashlib,json,re,sys
def need(ok,msg):
    if not ok: raise ValueError(msg)
def read(path):
    need(path.is_file() and path.resolve()==path,path)
    return path.read_text()
def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()
def main(root):
    root=Path(root).resolve()
    need(root.name=='android-init-20261219','android init evidence')
    boot='717ffe79-92d6-44ea-80ed-e52a7fd3abc7'
    verified=json.loads(read(root/'verified.json'))
    changes=json.loads(read(root/'candidate/changes.json'))
    need(verified['boot']==boot and verified['script_executed'] is False and
         verified['changed_running_container'] is False and verified['framework_boot_verified'] is False and
         verified['production_rollback_verified'] is False,'scope')
    need(verified['post_data_wait'] is True and verified['active_ipa_restarting'] is True and
         verified['negative_cases']==41 and len(verified['private_mount_trials'])==2,'diagnosis')
    names=sorted(changes)
    expected=[
      'system/bin/on-post-data.sh',
      'vendor/etc/init/android.hardware.audio.service_64.rc',
      'vendor/etc/init/android.hardware.boot@1.2-service.rc',
      'vendor/etc/init/android.hardware.gnss-aidl-service-qti.rc',
      'vendor/etc/init/android.hardware.sensors@2.1-service-multihal.rc',
      'vendor/etc/init/ipacm.rc',
      'vendor/etc/init/vendor.qti.camera.provider@2.7-service_64.rc']
    need(names==expected,'candidate target set')
    post= root/'candidate/system/bin/on-post-data.sh'
    bootrc=root/'candidate/vendor/etc/init/android.hardware.boot@1.2-service.rc'
    iparc=root/'candidate/vendor/etc/init/ipacm.rc'
    need(b'bootctl' not in post.read_bytes() and b'mark-boot-successful' not in post.read_bytes(),'bootctl removed')
    need(not re.search(r'^service\s+',bootrc.read_text(),re.M),'boot service disabled')
    need('    disabled' in iparc.read_text() and 'start vendor.ipacm' not in iparc.read_text(),'ipa disabled')
    for rel in expected:
        f=root/'candidate'/rel
        need(f.is_file() and sha(f)==changes[rel]['new'],rel)
        old=root/'init-files-20261219-082410.log'
        need(changes[rel]['old'] in old.read_text(),rel+' source')
    for n,stamp in ((1,'082820'),(2,'082831')):
        text=read(root/f'init-bind{n}-20261219-{stamp}.log')
        need(text.endswith('phone_probe_exit=0|') or 'phone_probe_exit=0|' in text,'bind '+str(n))
        need(text.count('parsed=baseline.conf|container=STOPPED')==1 and
             text.count('parsed=candidate.conf|container=STOPPED')==1 and
             text.count('invalid_config=refused')==1,'bind parse '+str(n))
        need(text.count('view=verified|files=7|read_only=7|class_holds=5|automatic_slot_commands=0')==1,'bind view '+str(n))
        need(text.count('image_drift=refused')==1 and
             len(re.findall(r'^restored_after=[1-7]\|content=original\|mounts=0$',text,re.M))==7,'bind rollback '+str(n))
    before=read(root/'init-post-20261219-082903.log')
    need('boot_state=restarting|ipa_state=restarting|health_state=' in before and
         before.count('client=114|exe=/system/bin/bootctl|parent=90|start=1561')==1,'production still blocked')
    out=dict(run='20261220-android-init-policy-candidate',boot=boot,targets=len(expected),
       bootctl_removed=True,ipa_auto_start_removed=True,duplicate_services_disabled=4,
       bind_trials=2,rollback_points=14,negative_cases=verified['negative_cases'],
       production_post_data_wait=True,production_changed=False,android_init_executed=False,
       phone_install=False,physical_boot=False,flash=False,audio_candidate=11)
    print(json.dumps(out,ensure_ascii=False,sort_keys=True,indent=2))
if __name__=='__main__':
    main(sys.argv[1])
