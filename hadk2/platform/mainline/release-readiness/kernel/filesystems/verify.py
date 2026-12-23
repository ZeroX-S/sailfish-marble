"""Check on-device config separately from block and protocol behavior in HVF."""
import re,json,hashlib,runpy,sys
from pathlib import Path
here=Path(__file__).resolve().parent
api=runpy.run_path(str(here/'run.py'));check=api['check']
release=api['release'];sample=api['sha'](api['payload'])
boot='717ffe79-92d6-44ea-80ed-e52a7fd3abc7'
def exact(s,*tokens):
    for t in tokens:check(s.splitlines().count(t)==1,t)
def errors(s):
    for token in ('BUG: ','Oops: ','mounted filesystem with errors','Kernel panic','WARNING: CPU:',
                  'Unknown symbol','unknown symbol','mount: mounting','I/O error','device or resource busy','guest_timeout'):
        check(token.lower() not in s.lower(),token)
    check('reboot: Power down' in s,'incomplete guest')
def block(s,phase):
    errors(s)
    exact(s,'kernel='+release+'|external_network=0','phase='+phase,'special_files=cuse,fuse',
          'lab=ok|filesystems=7|remote_mounts=0','fs_rc=0')
    for name in ('btrfs','f2fs','nfs','nfs4','ext4','vfat'):exact(s,'builtin='+name)
    for name in ('udf','cifs','smb3','exfat','ntfs3','fuse'):exact(s,'registered='+name)
    check(re.findall('^loaded=(.+)$',s,re.M)==api['mods'],'module order')
    seen=set()
    for fs in api['filesystems']:
        exact(s,'verified='+fs+'|phase='+phase+'|sha='+sample)
        match=re.findall(r'^testing='+fs+r'\|node=(/dev/vd[a-g])$',s,re.M)
        check(len(match)==1 and match[0] not in seen,'disk association')
        node=match[0];seen.add(node)
        rows=re.findall('^'+node+' /mnt '+fs+' (.+)$',s,re.M)
        modes=[line.split(',')[0] for line in rows]
        expect=dict(write=['rw'],read=['ro'],clean=['rw','ro'])
        check(modes==expect[phase],(fs,modes))
        if phase=='read':exact(s,'denied='+fs)
    check(len(seen)==7 and s.count('verified=')==7,'devices')
def share(s,kind):
    errors(s)
    typ,vers,src=('nfs4','4.1','127.0.0.1:/lab') if kind=='nfs' else ('cifs','3.1.1','//127.0.0.1/lab')
    exact(s,'scope='+release+'|interfaces=lo|disks=0',f'server={typ}|target={src}','upload=pass',
          'readback='+typ+'|sha='+sample+'|ro=denied',f'cleanup={typ}|deleted=1|mounts=0','share_rc=0')
    rows=re.findall('^'+re.escape(src)+' /mnt '+typ+' (.+?) 0 0$',s,re.M)
    check([m.split(',')[0] for m in rows]==['rw','ro','rw','ro'],'rw ro rw ro')
    for row in rows:
        check({'vers='+vers,'addr=127.0.0.1','nodev','nosuid','noexec'}<=set(row.split(',')),typ+' mount')
    if kind=='smb':exact(s,'smb_local_compare=pass')
def verify(d):
    device=(d/'device.log').read_text()
    exact(device,'boot='+boot,'kernel=7.2.8','end='+boot,'system_failed=0','# CONFIG_CIFS is not set','not_found=cifs',
          'CONFIG_UDF_FS=m','CONFIG_NFS_FS=y','CONFIG_BTRFS_FS=y','CONFIG_F2FS_FS=y',
          'mount=/|dm=sailfish-root|slave=sda33|filesystem=ext4','mount=/home|dm=sailfish-home|slave=sda33|filesystem=ext4')
    for fs in ('btrfs','f2fs','nfs','nfs4','ext4','vfat'):exact(device,'registered='+fs)
    check(re.search('^available=udf\\|sha=[0-9a-f]{64}$',device,re.M),'UDF module')
    for f,h in [('media.tar.gz','d229ed26fcb70ae7ac0987a961581f4867991515e4d55dc1fc161942504c837c'),
                ('servers.tar.gz','8ac43a3ee526a63a806b79798accdbae7b3a5ead48e4872955ca10a6d3cd95bb'),
                ('server-files.sha256','9e29ff037a3eff30eb2890a84c2c9d236eb77a16a0bbf50a1a8e2a7c9ca8f33b')]:
        check(api['sha']((d/f).read_bytes())==h,f)
    tree=d.parent/'kernel-power-20261219/release-tree/metadata'
    check(api['sha']((tree/'Image').read_bytes())=='5a6c14eb70697d5e1483cdae6019ab031ef87d9ce1cf4637161006105478fde0','image')
    exact((tree/'.config').read_text(),'CONFIG_CIFS=m','# CONFIG_CIFS_ALLOW_INSECURE_LEGACY is not set','CONFIG_UDF_FS=m')
    for run in (3,4):
        for phase in ('write','read','clean'):
            block((d/f'run{run}/{phase}.log').read_text(),phase)
    for run in (5,6):
        for kind in ('smb','nfs'):share((d/f'{kind}{run}.log').read_text(),kind)
    negative=0
    for function,tag,name,words in [(block,'read','run4/read.log',['denied=btrfs','registered=udf','builtin=nfs4',
            'loaded=cifs','verified=exfat','fs_rc=0','special_files=cuse,fuse',sample]),
            (share,'smb','smb6.log',['smb_local_compare=pass','vers=3.1.1','ro=denied','deleted=1','interfaces=lo']),
            (share,'nfs','nfs6.log',['upload=pass','vers=4.1','mounts=0','addr=127.0.0.1 0 0','share_rc=0'])]:
        s=(d/name).read_text()
        for word in words:
            try:function(s.replace(word,'absent',1),tag)
            except ValueError:negative+=1;continue
            raise ValueError('ignored '+word)
    return dict(boot=boot,phone='7.2.8',phone_cifs=False,phone_mount_attempts=0,hadk_135_accepted=False,
                candidate=release,local_filesystems=list(api['filesystems']),block_sequences=2,block_boots=6,
                registered_modules=api['mods'],network_filesystems={'SMB3.1.1':2,'NFS4.1':2},loopback_only=True,
                sample_bytes=len(api['payload']),sample_sha256=sample,negative_checks=negative)
if __name__=='__main__':print(json.dumps(verify(Path(sys.argv[1])),indent=2,sort_keys=True))
