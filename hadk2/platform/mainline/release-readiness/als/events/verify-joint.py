#!/usr/bin/env python3
"""Validate the bounded 48-package receipt and observed production states offline."""
import json,re,sys,tarfile
from pathlib import Path
from headers import check,digest
from verify import exact,one,BOOT
from joint_policy import files,metadata,NEW
from policy_trial import PAYLOAD,RPM,ORIGINAL,sha

def replay(text,missing):
    run=one(text,r'^run=(marble-board[.]\w+)\|boot='+BOOT+r'\|kernel=7.2.8$')
    exact(text,'limits=cpu0|nice=19|ram_mib=832|jobs=1','SHA256SUMS: OK','target_abi=7.2.8-marble-hadk2',
          'input=verified|packages=95|device_headers=795|board_headers=40|static_deltas=10|absent_links=8',
          'baseline=verified|static_files=1135|overlay=10|radio=template','negative=missing-kernel-rejected','negative=early-kernel-removal-rejected',
          'rollback=verified|headers=795|static_state=24456cd676b7eaab0baa554d38061ee82304d838a6077f0e7c31fab2c492017b|old_abi=restored',
          'template=verified','clean_hybris=upgrade-and-downgrade-verified|packages=6','after_clean_erase=754','clean_static=46',
          'clean_board=verified|base_headers=754|rpm_install_verify_erase=43|scriptlets=not_executed|os_image=not_tested',
          'mobile_pair=verified|headers=797|common=796|substitution=droid-config-halium-marble|candidate_only=48|hybris=6',
          'cleanup=0','transfer_cleaned=yes|rc=0','phone_exit=0',
          'sailfish_test=ready|run='+run+'|scope=tmpfs-board-rpm|production_modified=0|boot_changed=0')
    check(text.endswith('transfer_cleaned=yes|rc=0\nphone_exit=0\n'),'end')
    paths=re.findall(r'^warning: file (\S+): remove failed: No such file or directory$',text,re.M)
    check(text.count('warning:')==8==len(set(missing)) and sorted(paths)==sorted(missing),'legacy link mismatch')
    stages=re.findall(r'^budget=(\w+)\|bat=(\d+)\|available_kib=(\d+)\|used_kib=(\d+)$',text,re.M)
    check([row[0] for row in stages]=='entry unpacked checked clone upgrade installed downgrade erase_kernel base clean installed erase_all completed'.split(),'ordered checkpoints')
    high=max(int(row[1]) for row in stages)
    low=min(int(row[2]) for row in stages)
    used=max(int(row[3]) for row in stages)
    check(high<355 and low>5000000 and 146000<used<=832*1024,'budgets')
    check(int(one(text,r'^before_temp=(\d+)$'))==int(stages[0][1]) and int(one(text,r'^after_temp=(\d+)$'))==int(stages[-1][1]),'temperatures')
    for tag in ['upgrade','clean']:
        start='script_body=pre|root='+tag+'|board=3|distribution=6|transaction_scripts=off'
        end='board='+tag+'|rpm_verify=42|kernel_modules=1393|loose=103|legacy_links=0|appledouble=0|scripts=disabled|dependencies=checked'
        exact(text,start,end)
        block=text.split(start)[1].split(end)[0]
        exact(block,'hybris='+tag+'|packages=6|verify=pass|new_graphics=1',
              *[k[1:]+': OK' for k in PAYLOAD],'usr/libexec/marble-usb/usb_moded: OK','usr/lib64/dsme/marble-iphb.so: OK')
    for line in ('pre: OK','bin/busybox: OK','ExecStart=/usr/libexec/marble-als/mce --systemd'):
        check(text.splitlines().count(line)==2,line)
    return dict(run=run,restored=[795,754],upgraded=48,board=41,kernel_modules=1393,hybris=6,common_headers=796,headers_each=797,
        checks=13,max_observed_battery_deci_c=high,min_observed_available_kib=low,max_observed_tmpfs_kib=used,limit_mib=832,
        legacy_warnings=8,other_warnings=0,script_body_replayed=2,transaction_scripts=False)

def phone(d):
    pre=(d/'mce6-check-20261219-073813.log').read_text()
    post=(d/'mce6-after-20261219-074253.log').read_text()
    for s in [pre,post]:
        exact(s,'boot='+BOOT+'|os=5.3.0.26|kernel=7.2.8|arch=aarch64','installed=adaptation-marble-native-aw88263s-0.1-11.aarch64',
              'installed=adaptation-marble-sensorfw-als-0.15.3-1.aarch64',ORIGINAL+'  /proc/335/exe','build_slot=idle','service_failures=0')
    ids=re.findall(r'^identity=.*$',pre,re.M)
    check(len(ids)==6 and ids==re.findall(r'^identity=.*$',post,re.M),'service restart')
    exact(pre,'screen=4','display=s "off"')
    exact(post,'screen=0','display=s "on"','joint_scratch=absent|activation=none',
          'audio11=preserved|top_legacy=Y|tdm_endpoint=2|pulse=14539|lipstick=14607')
    check(len(set(re.findall(r'^([-.a-z0-9]+[.]ko): OK$',post,re.M)))==6,'audio')
    live=(d/'mce6-live-20261219-074259.log').read_text()
    exact(live,'boot='+BOOT,'end='+BOOT,'probe=lux|(tu) 0 0','display=s "on"',
        'mapped=665203|/usr/lib64/sensord-qt5/libalssensor-qt5.so','mapped=665205|/usr/lib64/sensord-qt5/libhybrisalsadaptor-qt5.so',
        'NeedDaemonReload=yes','/sys/class/backlight/ae94000.dsi.0/brightness=859','failed=0')
    times=[]
    for key,bl,source in [('dimmed',84,'active-20261219-074311'),('off',0,'later-20261219-074329')]:
        s=(d/('mce6-'+source+'.log')).read_text()
        exact(s,'boot='+BOOT,'daemon=7872','als_enabled=v b true','als_autobrightness=v b true','end='+BOOT+'|pid=7872')
        samples=re.findall(r'^poll=(\d+)\|uptime=([\d.]+)\ncurrent=s "(\w+)"\nbrightness=(\d+)\ncached=\(tu\) (\d+) (\d+)$',s,re.M)
        check([(int(i),mode,int(b),int(t),int(v)) for i,u,mode,b,t,v in samples]==[(i,key,bl,0,0) for i in (1,2,3)],key)
        times.extend(float(u) for _,u,*__ in samples)
    check(all(b>a for a,b in zip(times,times[1:])),'observation order')
    return dict(unchanged_services=6,audio_candidate=11,audio_files=6,auto_brightness=True,als_enabled=True,
        states=['on','dimmed','off'],backlight=[859,84,0],cache_time_zero=7,production_activated=False,physical_wake_cause=None)

def verify(d):
    target=d/'policy-joint'
    check(digest(target/'run.sh')=='ae009b6c27de16473c20e765c917531e31d969bc24b4c3409b8732a8b3c472ed','executed recipe')
    check(digest(target/'mobile.sha256')=='fdcd789dd2c03403950edb94f70860324e8c4d57573f7cbaef46d48455ebb41f','input manifest')
    for k,b in files(d).items():check((target/k).read_bytes()==b,k)
    rows,_=metadata(d)
    check(rows[NEW]==RPM['hadk2.rpm'] and digest(d/'build16/hadk2.rpm')==rows[NEW],'ALS package')
    with tarfile.open(d/'integration/mobile.tar','r:') as tf:
        raw=tf.extractfile('absent').read()
        check(sha(raw)==rows['absent'],'legacy link manifest')
        absent=raw.decode().splitlines()
    sent=json.loads((target/'sent.json').read_text())
    check(sent['bytes']==150046720 and sent['limit']==1048576 and sent['bytes']/sent['elapsed']<=sent['limit'],'rate')
    check(sent['sha256']=='b466cb71d3c4af1c486cc183d6e6ea11761c1ae40cd91847f7e6f225f44bcd6d','saved stream receipt')
    text=(target/'run.log').read_text()
    outcome=replay(text,absent)
    check(digest(target/'run.log')=='e5abd3ac943173609fa3e8e6482866f50692fafe6455b7ba1e3d6c41076f83c2','record')
    before=(d/'policy-joint-before-bb/run.log').read_text()
    exact(before,'transfer_cleaned=yes|rc=2','phone_exit=2')
    check('bb: parameter not set' in before and 'baseline=verified' not in before,'earlier exit')
    wrong=['limits=cpu0','cleanup=0','transfer_cleaned=yes','phone_exit=0','after_clean_erase=754',
        'missing-kernel-rejected','early-kernel-removal-rejected','rollback=verified','used_kib=637888','boot='+BOOT,'pre: OK',
        'hybris=clean','script_body=pre|root=upgrade','board=clean','board=upgrade','kernel_modules=1393','common=796',
        'candidate_only=48',absent[0],'SHA256SUMS: OK','scripts=disabled','production_modified=0','ExecStart=',*[p[1:]+': OK' for p in PAYLOAD]]
    for word in wrong:
        check(word in text,word)
        try:replay(text.replace(word,'REMOVED',1),absent)
        except ValueError:continue
        raise ValueError(word)
    return dict(boot=BOOT,revision=6,changed_rpms=1,assembly=outcome,host_stream=sent,stream_rehashed_offline=False,
        archived_input_manifest_checked=True,post=phone(d),negative_cases=len(wrong),real_boot=False,real_rollback=False,hadk98=False)
if __name__=='__main__':print(json.dumps(verify(Path(sys.argv[1]).resolve()),sort_keys=True,indent=2))
