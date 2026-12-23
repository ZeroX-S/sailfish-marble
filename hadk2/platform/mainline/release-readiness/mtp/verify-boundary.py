"""Check the observed Android-to-host USB boundary, not a future boot guarantee."""
from pathlib import Path
from collections import Counter
import re,runpy,sys,json
base=runpy.run_path(str(Path(__file__).with_name('verify.py')))
check=base['need'];exact=base['exact'];boot=base['boot']
def verify(state,rules):
    for text in [state,rules]:exact(text,'boot='+boot,'end='+boot,'android_pid=1445')
    exact(rules,'android_mount=/sys|flags=ro,relatime','container_cfg=0','host_udc=a600000.usb',
          'usb_moded=994','host_state=configured','adbd_processes=0','android=ro.build.version.sdk|value=32',
          'android=sys.usb.controller|value=a600000.usb')
    for key in ('sys.usb.config','sys.usb.state','sys.usb.configfs','sys.usb.ffs.ready'):
        exact(rules,'android='+key+'|value=')
    for path in ('/config/usb_gadget/g1/UDC','/sys/kernel/config/usb_gadget/g1/UDC'):
        exact(rules,'node='+path+'|android=0|host=1|same=0')
        exact(state,'access='+path+'|present=0|writable=0')
    check('usb_rw_mount=' not in state and 'configfs_mount=' not in state and '|writable=1' not in state,'unexpected writable mount')
    exact(state,'visible_gadget_count=0','usb_processes=0','access=/config|present=1|writable=0',
          'access=/sys/kernel/config|present=1|writable=0','access=/sys/class/udc/a600000.usb/state|present=1|writable=0',
          'property=ro.hardware|unknown','property=ro.boot.init_rc|','not_found=/init.unknown.rc',
          'not_found=/vendor/etc/init/hw/init.unknown.rc','binary=/system/bin/usbd_DISABLED|present=0',
          'declaration=/system/etc/init/usbd.rc|usbd|/system/bin/usbd_DISABLED',
          'import=/vendor/etc/init/hw/init.qcom.rc|/vendor/etc/init/hw/init.qcom.usb.rc')
    for a in ('vendor.usb-hal-1-1','vendor.usb-hal-1-2'):
        for f in ('oneshot','override','disabled'):exact(state,f'flag={a}|{f}|')
    for svc in ('adbd','usbd','vendor.usb-hal-1-1','vendor.usb-hal-1-2','vendor.usb-hal-1-3','vendor.usb-gadget-hal-1-2','vendor.usb-gadget-hal-1-0'):
        exact(state,'property=init.svc.'+svc+'|')
    for dest in re.findall(r'^direct_import=[^|]+\|(.+)$',state,re.M):
        check('qcom' not in dest and 'usb' not in dest,'extra direct USB import')
    files=re.findall('^input=(.*)$',rules,re.M)
    check(len(files)==len(set(files))==225,'rc file count')
    details=Counter(re.findall(r'^rule=[^|]+\|\d+\|(\w+)\|',rules,re.M))
    check(details==dict(node=1402,trigger=127,property=88,other=35),'rule inventory')
    check(rules.count('rule=/vendor/etc/init/hw/init.qcom.usb.rc|')==1642,'vendor rules')
    return dict(boot=boot,init_files=len(files),usb_rc_hits=dict(details),qcom_usb_hits=1642,
                host_usb_moded_pid=994,android_sysfs='ro',android_configfs_mounted=False,
                visible_android_gadgets=0,android_usb_processes_seen=0,physical_mode_changed=False,
                historical_writes_assessed=False,changing_roles_assessed=False,hadk_125_accepted=False)
def main(d):
    state=(d/'active3.log').read_text()
    rules=(d/'android1.log').read_text()
    check(state==(d/'android-active-2.log').read_text() and rules==(d/'android-usb-2.log').read_text(),'repeat observations')
    result=verify(state,rules)
    cases=[('property=init.svc.adbd|\n','property=init.svc.adbd|running\n'),('writable=0','writable=1'),
           ('visible_gadget_count=0','visible_gadget_count=1'),('property=ro.hardware|unknown','property=ro.hardware|qcom'),
           ('usb_processes=0','usb_processes=1'),('usb_processes=0','usb_processes=0\nconfigfs_mount=/config'),
           ('usb_processes=0','usb_processes=0\ndirect_import=/vendor/init.rc|/vendor/etc/init/hw/init.qcom.usb.rc')]
    for old,new in cases:
        try:verify(state.replace(old,new,1),rules)
        except ValueError:continue
        raise ValueError('accepted '+new)
    return dict(result,samples=2,negative_cases=len(cases))
if __name__=='__main__':print(json.dumps(main(Path(sys.argv[1])),indent=2,sort_keys=True))
