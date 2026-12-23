"""Generate the selected-profile init and a separate, testable guard."""
from material import *

INIT='57813c385969840c331ad650c3f8158821544d3a7c1aab68e280c36ef1623ce8'
BASE_BOARD='50749bf65d95789b75759ab6bd720d7b8aba8cbaebe0f6d26ba3b460526595e1'
sys.path.insert(0, str(HERE.parent/'early-log'))
from bundle import read_fdt

def cmdline(d):
    path = work(d)/'monitor-lifecycle-20261219/offline-12-inputs.dtb'
    base=bytes(read_fdt(checked(path,BASE_BOARD))['/chosen/bootargs'])
    need(sha(base)==DT_ORIG and base[-1:]==b'\0' and len(base.split())==26 and b'marble.hardware_policy' not in base,'original DT')
    need(sha(base[:-1]+b'\n')==PROC_ORIG,'phone used original command')
    return base[:-1]+ARGS

def guard(d, data):
    args=cmdline(d)
    paths=sorted(p[1:] for p in data)
    targets={k[1:]:v for k,v in links(d).items()}
    parents={str(parent) for k in paths+list(targets) for parent in Path(k).parents if str(parent)!='.'}
    parents.update(['dev','proc','run','sys','home'])
    meta=''.join(f'{k} 0:0:{data["/"+k][0]:o}:1:{len(data["/"+k][1])}\n' for k in paths)
    need(all(re.fullmatch(r'[A-Za-z0-9+._@/-]+',p) for p in paths+list(parents)),'plain paths')
    s=(HERE/'guard.sh').read_text().split('\n',1)[1]
    for key,value in {
        'PROC_PIN':sha(args+b'\n'),'DT_PIN':sha(args+b'\0'),
        'TRIAL_PARENTS':' '.join(sorted(parents)),
        'TRIAL_FILES;':' '.join(paths)+';', 'TRIAL_FILES)':' '.join(paths)+')',
        'METADATA_PIN':sha(meta.encode()),
        'TRIAL_DIGESTS':'\n'.join(sha(data['/'+p][1])+'  '+p for p in paths),
        'TRIAL_LINKS\n':'\n'.join(p+' '+v for p,v in sorted(targets.items()))+'\n',
        'ALLOWED_RULES':'|'.join(p for p in paths if '.service.d/' in p and p.endswith('.conf'))}.items():
        need(s.count(key)==1,key)
        s=s.replace(key,value)
    subprocess.run(['sh','-n'],input=s.encode(),check=True,timeout=2)
    return s

def render(d, data):
    src=checked(work(d)/'early-log-20261219/staged/init.preview',INIT).decode()
    start=src.index('scale_off\nattempt=0')
    s=src[:start]+guard(d,data)+(HERE/'volume.sh').read_text().split('\n',1)[1]+'''
trial_args || rescue trial-arguments
bb tr '\\000' '\\n' </proc/device-tree/compatible | bb grep -Fxq xiaomi,marble || rescue trial-device
'''+src[start:]
    s=s.replace('identified=1\n', 'trial_geometry || rescue trial-geometry\nidentified=1\n')
    at=s.index('# Inspect only the expected root.')
    end=s.index('validate_root(){',at)
    s=s[:at]+'''# Dedicated trial. Never remount the installed OS or home read-write.
# Pin all activated mappings to this one PV and require both known LVs.
trial_volumes || rescue trial-volumes
protect_device /dev/mapper/sailfish-root
protect_device /dev/mapper/sailfish-home
protect_device "$pv"
[ ! -e /run/marble-protection-failed ] || rescue trial-block-protection
trial_clean_ext4 "$root" || rescue trial-unclean
bb mkdir -m 700 /run/marble-trial /run/marble-trial/source || rescue trial-path
bb mount -n -t ext4 -o ro,noload,nodev,nosuid,noexec "$root" /run/marble-trial/source || rescue trial-source
trial_overlay || rescue trial-overlay
'''+s[end:]
    a=s.index('validate_root\nbb umount /sysroot')
    b=s.index('validate_root\n[ -x',a)
    s=s[:a]+s[b:]
    marker='bb touch /run/marble-hardware\n'
    need(s.count(marker)==1,'publish point')
    s=s.replace(marker,'''trial_args && trial_files /sysroot || rescue trial-final
printf '%s\\n' 'trial=9|storage=overlay|confirmation=held|profile=hardware_policy' > /run/marble-trial/selected || rescue trial-marker
'''+marker)
    need('rw,noatime' not in s and 'lvcreate' not in s and s.count('exec /bin/busybox sh /recovery')==1 and
         s.index('trial_args || rescue') < s.index('trial_geometry || rescue') < s.index('vgchange -ay') < s.index('trial_volumes || rescue') < s.index('trial_overlay || rescue') <
         s.index('validate_root\n') < s.index('trial-final') < s.index(marker) < s.index('switch_root /sysroot'),'trial order')
    subprocess.run(['sh','-n'],input=s.encode(),check=True,timeout=3)
    return s.encode()

if __name__=='__main__':
    os.umask(0o077)
    d = Path(sys.argv[1]).absolute()
    data = payload(d)
    out = d/'derived'
    out.mkdir()
    for name,b in {'guard':guard(d,data).encode(),'init':render(d,data),'cmdline':cmdline(d)+b'\n','bootargs':cmdline(d)+b'\0'}.items():
        (out/name).write_bytes(b)
        print(name,len(b),sha(b))
