"""Replay anonymous phone accounting and synthetic ext4 enforcement separately."""
import hashlib,json,sys,re
from pathlib import Path
here=Path(__file__).resolve().parent
boot='717ffe79-92d6-44ea-80ed-e52a7fd3abc7'
def check(ok,msg):
    if not ok:raise ValueError(msg)
def exact(s,*rows):
    for row in rows:check(s.splitlines().count(row)==1,row)
def phone(s):
    exact(s,'boot='+boot,'end='+boot,'action=measure','exit=0|failed=0|display=4',
          'own_quota=read|uid=100000|ext4=1|hard=0|soft=0|inode_hard=0|inode_soft=0',
          'readback=pass|bytes=1048576|links=0','extent_mapping=0|block_size=4096',
          'accounting=pass|limit_changes=0|visible_files=0')
    rows=[(n,int(b),int(i)) for n,b,i in re.findall(r'^step=(\w+)\|space_delta=(\d+)\|inodes_delta=(\d+)$',s,re.M)]
    check(rows==[('open',0,1),('synced',1052672,1),('truncated',266240,1),('small',32768,1),('empty',0,1),('closed',0,0)],'quota steps')
    sizes=[tuple(map(int,r)) for r in re.findall(r'^size=(\d+)\|allocated=(\d+)\|block_size=4096\|quota_delta=(\d+)$',s,re.M)]
    check([r[0] for r in sizes]==[1048576,262144,32768,0],'logical size')
    for (_,reported,_),(n,allocated,used) in zip(rows[1:],sizes):
        check(reported==used==allocated==n+4096*(n>12*4096),'block accounting')
    check(s.count('phone_probe_exit=0')==1 and s.count('phone_probe_exit=')==1,'exit')
    return sizes
def lab(s,phase):
    exact(s,'test_disk=marble-quota-virt|sectors=1048576','quota_lab='+phase+'|kernel=7.2.8-marble-hadk2',
          'unmount=pass','quota_rc=0')
    check('reboot: Power down' in s and not any(t in s for t in ('Kernel panic','WARNING: CPU:','child_failed','Oops:','BUG: ')),'guest exit')
    check(re.search('^/dev/vda /home ext4 rw,.*usrquota 0 0$',s,re.M),'quota not mounted')
    rows=[tuple(map(int,r)) for r in re.findall(r'^charged=(\d+)\|inodes=(\d+)\|cap=(\d+)$',s,re.M)]
    if phase=='create':
        exact(s,'limit_enforced=EDQUOT|logical=61440|charged=65536|uid=100000')
        check(rows==[(0,0,0),(0,0,64),(49152,1,64),(57344,1,64),(65536,1,64),(65536,1,64)],'charged blocks')
    else:
        exact(s,'persisted=pass|blocks=15','reset=pass|limits=0|files=0')
        check(rows==[(65536,1,64),(49152,1,64),(0,0,64),(0,0,0)],'recovered quota')
def report(d):
    def log(name):return (d/(name+'.log')).read_text()
    for file,h in [(d/'account-v3','f464d048aa8b8ec114a343f993ce6ae3b66966d093d3c9556a5db14b009103fc'),
                   (here/'account.c','99074695ce37d1b58f3ae0ac36acdab6e4cfa07522b46c9284aef6c2046717f8'),
                   (here/'guest-policy.c','5e7e2a0204b9ee6f81909ef254359bbc897a7ec45908c65f99b4f64e14c54023'),
                   (d/'guest-policy','9c25cce41e3567e97d27770057fff1fbd23155a380d1c23ce739406634afed3e'),
                   (d/'blank.ext4.gz','d4342be956ea61a093255f641db52b3b855d9e00d0cc38bac9f0e953d7468bfc')]:
        check(hashlib.sha256(file.read_bytes()).hexdigest()==h,file)
    a=log('v3-trial');b=log('v3-replay')
    check(re.findall(r'^run=(.+)$',a,re.M)!=re.findall(r'^run=(.+)$',b,re.M),'distinct work')
    sizes=phone(a)
    check(phone(b)==sizes,'repeat')
    check('exit=11' in log('actual1') and 'exit=17' in log('v2-trial'),'logical size control')
    for i in (2,3):
        for stage in ('create','verify'):lab(log('guest%d/%s'%(i,stage)),stage)
    tests=['links=0','space_delta=0|inodes_delta=0','step=small','step=truncated','quota_delta=1052672','inodes_delta=1','limit_changes=0','extent_mapping=0','boot='+boot]
    for bad in tests:
        try:phone(a.replace(bad,'removed',1))
        except ValueError:continue
        raise ValueError('accepted missing '+bad)
    return dict(boot=boot,anonymous_file_runs=2,size_allocated_charged=sizes,usage_after_close=0,
                inode_delta_after_close=0,active_device_limit=False,phone_policy_changed=False,
                enforcement_tested='HVF only',hard_limit_bytes=65536,charged_data_bytes=61440,quota_denied='EDQUOT',
                guest_sequences=2,guest_boots=4,phone_reboot_persistence=False,negative_checks=len(tests))
if __name__=='__main__':print(json.dumps(report(Path(sys.argv[1])),indent=2,sort_keys=True))
