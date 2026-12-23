"""Read fixed, already measured RPMs as data. No scriptlets and no full root."""
import hashlib, io, json, os, re, stat, subprocess, sys, tarfile, time
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent / 'standalone'))
from rpmfiles import table, files, need

BIND = '9af994b297531f259e472865682ad9d4a166e95656868a23e53b0f7e1922dabf'
POLICY = '5acb172f1f3094e05c6e25399b83879b297eb5241feafa7dbe8f1b660fc7e99d'
CONFIG = 'ed26da2838e7cbacb8fc37a3fe5da31bf1a351940308f714fd42148eb437cece'
OBSERVED = '717ffe79-92d6-44ea-80ed-e52a7fd3abc7'
ETC = '/etc/systemd/system/'
LIB = '/usr/lib/systemd/system/'
SLOT = 'marble-ab-mark-successful.service'
HAL = 'droid-hal-init.service'
HOLD = ETC + SLOT + '.d/99-offline-trial.conf'
DROP = LIB + HAL + '.d/zzz-marble-hardware-policy.conf'
LAUNCH = '/usr/libexec/marble-policy-launch/'
AUDIO = '/usr/share/marble-native-aw88263s/'
DEP = '/lib/modules/7.2.8-marble-hadk2/modules.dep'
IDENTITY = '/etc/marble-trial9'
ARGS = b' marble.hardware_policy=1'
PROC_ORIG = '8b3d08fa3f43235b8c5ffbd7adbe5e7b89dd73f4d617ce184b8f98ce0b41ee01'
DT_ORIG = 'ec9d9f91eccecc305ed05e226ec3daf275a2a57de9b97976e197e74fa6a5fe2b'

def sha(b):
    return hashlib.sha256(b).hexdigest()

def checked(path, digest):
    need(path.is_file() and not path.is_symlink() and path.stat().st_size < 16000000, path)
    blob = path.read_bytes()
    need(sha(blob) == digest, path)
    return blob

def work(d):
    need(os.getuid() != 0 and d == d.resolve(strict=True) and d.name == 'paired-trial-20261219'
         and d.parent.name == 'marble-mainline' and d.stat().st_mode & 0o077 == 0, 'private workspace')
    return d.parent

def rpm(raw, select):
    f = io.BytesIO(raw)
    need(f.read(96)[:4] == bytes.fromhex('edabeedb'), 'rpm lead')
    sig, _ = table(f)
    f.seek((-f.tell()) % 8, 1)
    tags, h = table(f)
    need(sig(269) == [h], 'header identity')
    listing = {p:(stat.S_IMODE(m),digest) for p,m,link,digest,flag in files(tags)
               if stat.S_ISREG(m) and select(p)}
    need(listing and all(re.fullmatch(r'/[a-zA-Z0-9._+@/-]+', p) and '..' not in p for p in listing), 'paths')
    # Select the named members in memory. No archive member is extracted to disk.
    data = subprocess.run(['bsdtar','-cf','-','--format','pax','@-'], input=raw, capture_output=True,
                          check=True, timeout=15).stdout
    result = {}
    with tarfile.open(fileobj=io.BytesIO(data), mode='r:') as t:
        for member in t:
            path = member.name.removeprefix('.')
            if path not in listing:
                continue
            mode, digest = listing[path]
            need(path not in result and member.isfile() and member.mode == mode
                 and member.uid == member.gid == 0 and member.size < 5000000, path)
            body = t.extractfile(member).read()
            need(sha(body) == digest, path)
            result[path] = (mode, body)
    need(listing.keys() == result.keys(), 'missing member')
    return result

def payload(d):
    w = work(d)
    a = w/'init-runtime-20261219'
    inv = json.loads(checked(w/'standalone-20261219/inventory.json',
                         '2a410b71ed446357eeeee205076917ba1e2d128ee8d2fced05cbd87f2d556e56'))
    layout = json.loads(checked(w/'standalone-20261219/layout.json',
                            '25861ae01cedb3dec2ee691841adebec1de92f3c68aadd7a8bfe4d91d0e6968f'))
    units = json.loads(checked(a/'unit-input.json','c2542132882c4c8739de51cf3699b099c717b056649cbe41fe8abc763a317484'))
    versions = {p:h for h,p in (s.split() for s in checked(a/'joint1/mobile.sha256',BIND).decode().splitlines())}
    need(len(versions) == 114 and len(units) == 6, 'joint9 membership')
    data = rpm(checked(a/'pack1/policy.rpm',POLICY), lambda p:True)
    need(versions['board/adaptation-marble-init-policy-0.1-1.hadk2.9.aarch64.rpm'] == POLICY and len(data)==58, 'policy')
    need(DROP in data and data[LAUNCH+'select.awk'][1] == (HERE.parent/'android-init/harness/select.awk').read_bytes(), 'selector')
    for name,x in units.items():
        need(versions[x['source']]==x['package_digest'], name)
        data[name] = (0o644,checked(a/'unit-input'/Path(name).name, x['digest']))
    # The unchanged packages are shared with the earlier private trial.
    with tarfile.open(w/'sensor-events-20261219/integration/mobile.tar','r:') as tar:
        for key,selection in [
            ('halium-official-std-0.1-19', {ETC+SLOT,'/usr/libexec/marble-official/start-android',
                '/etc/modprobe.d/90-marble-ir-quarantine.conf',ETC+'marble-ir.service.d/90-quarantine.conf'}),
            ('startup-readiness-0.1-2', {'/usr/libexec/marble-startup/prepare-graphics.sh'}),
            ('native-aw88263s-0.1-11', None)]:
            k = 'board/adaptation-marble-'+key+'.hadk2.2.aarch64.rpm'
            entry = tar.getmember(k)
            need(entry.isfile() and entry.size < 7500000, k)
            raw = tar.extractfile(entry).read()
            need(sha(raw) == versions[k], k)
            part = rpm(raw, lambda p:selection is None or p in selection)
            need((len(part)==10 if selection is None else part.keys()==selection) and not data.keys() & part.keys(), k)
            data.update(part)
            time.sleep(.14)
    for key,file in [('droid-config-halium', LIB+HAL), ('systemd','/usr/lib/systemd/systemd'),
                     ('glibc','/lib/ld-linux-aarch64.so.1')]:
        source, = [v for v in inv['assembly'] if v['name']==key]
        raw = checked(w/source['relative'],source['sha256'])
        data.update(rpm(raw,lambda p:p==file))
        time.sleep(.12)
    kernel = w/'kernel-power-20261219/release-tree'
    data[DEP] = (0o644,checked(kernel/DEP[1:], layout['boot_files'][DEP]))
    conf = checked(kernel/'metadata/.config',CONFIG).decode().splitlines()
    for key in ('EXT4_FS','OVERLAY_FS','TMPFS','TMPFS_XATTR','BLK_DEV_DM'):
        need('CONFIG_'+key+'=y' in conf, key)
    for name,digest in {**layout['boot_files'],LIB+HAL:layout['required_targets'][LIB+HAL],
                        **{k:v for k,v in layout['payload_sha256'].items() if 'quarantine' in k}}.items():
        need(sha(data[name][1])==digest,name)
    need(sum(p.startswith(AUDIO) and p.endswith('.ko') for p in data)==6, 'candidate 11')
    data[HOLD] = (0o644, layout['profile']['files'][HOLD].encode())
    need(data[HOLD][1] == b'[Unit]\nConditionPathExists=!/\n', 'no confirmation')
    data['/etc/fstab'] = (0o644, b'# Marble volatile trial 9. Root is already mounted. No other volumes.\n')
    data[IDENTITY] = (0o644, f'marble=trial9\ninputs={BIND}\npolicy={POLICY}\naudio=11\n'.encode())
    need(len(data)==86 and sha(data[ETC+SLOT][1])=='e1f1fce8e1c7d506da0266a321b4d58c87d5535ebc92c9f6bdcbc20475c74c4a', 'control inputs')
    return data

def links(d):
    layout = json.loads(checked(work(d)/'standalone-20261219/layout.json',
                                '25861ae01cedb3dec2ee691841adebec1de92f3c68aadd7a8bfe4d91d0e6968f'))
    return {**layout['profile']['mask'],ETC+'graphical.target.wants/'+SLOT:'../'+SLOT,
            ETC+'graphical.target.wants/'+HAL:LIB+HAL}

def manifest(d,data):
    entries = {p:dict(mode=oct(m),digest=sha(b),size=len(b)) for p,(m,b) in sorted(data.items())}
    return dict(root_files=entries,links=links(d),parts_sha256=BIND,policy_rpm=POLICY,
                kernel_config=CONFIG,trial_only=True,root_complete=False,booted=False)

if __name__=='__main__':
    folder=Path(sys.argv[1]).absolute()
    print(json.dumps(manifest(folder,payload(folder)),indent=2,sort_keys=True))
