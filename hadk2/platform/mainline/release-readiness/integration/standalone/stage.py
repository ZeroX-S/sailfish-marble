"""Apply a pinned test profile only in a disposable directory, with rollback.
No executable from the target is run and no device or systemd access is needed.
"""
from pathlib import Path
import hashlib,os,stat,json

PIN='25861ae01cedb3dec2ee691841adebec1de92f3c68aadd7a8bfe4d91d0e6968f'
TRIAL9='9159b50c5cd15333664a4a3eaa8c6d4f9960e5c942b7285b1909943dcdba92fc'
def require(ok,why):
    if not ok:raise ValueError(why)
def load(blob):
    require(hashlib.sha256(blob).hexdigest()==PIN,'unrecognized lab profile')
    return json.loads(blob)
def check_root(root):
    require(root==root.resolve(strict=True) and root.name=='isolated-view' and root.is_dir(),'non-lab root')
    require(root.parent.name.startswith('marble-layout.') and root.parent.stat().st_mode&0o077==0,'private parent')
    require(root.stat().st_dev!=Path('/').stat().st_dev or not os.path.samefile(root,'/'),'host root')
    for p in ('run/systemd','dev/block','proc/1','run/marble-hardware','run/dbus'):
        require(not os.path.lexists(root/p),'active view')
def path_in(root,key):
    rel=key.removeprefix('/')
    require(key=='/'+rel and all(k not in ('','.','..') for k in rel.split('/')),'path')
    dest=root/rel
    require(dest.parent.resolve()==dest.parent,'indirect parent '+key)
    return dest
def content(file,h):
    require(not file.is_symlink() and file.is_file() and file.stat().st_nlink==1 and file.stat().st_size<8_000_000,str(file))
    require(hashlib.sha256(file.read_bytes()).hexdigest()==h,'mismatched '+file.name)
def link(file,target):
    require(file.is_symlink() and os.readlink(file)==target,'unexpected link '+str(file))
UNIT='marble-ab-mark-successful.service'
ETC='/etc/systemd/system/'
HOLD=ETC+UNIT+'.d/99-offline-trial.conf'
UNIT_HASH='e1f1fce8e1c7d506da0266a321b4d58c87d5535ebc92c9f6bdcbc20475c74c4a'
def check_trial_hold(root,plan,staged):
    # Keep the Wants link RPM-owned. Make sure there is exactly one known
    # execution condition after staging and no competing drop-in.
    service=path_in(root,ETC+UNIT)
    content(service,UNIT_HASH)
    require(stat.S_IMODE(service.stat().st_mode)==0o644,'slot unit mode')
    link(path_in(root,ETC+'graphical.target.wants/'+UNIT),'../'+UNIT)
    require(plan['profile']['files'].get(HOLD)=='[Unit]\nConditionPathExists=!/\n','hold missing from profile')
    allowed={path_in(root,HOLD)} if staged else set()
    found=set()
    prefixes=(UNIT+'.d','marble-ab-mark-.service.d','marble-ab-.service.d','marble-.service.d','service.d')
    for directory in (ETC,'/usr/local/lib/systemd/system/','/usr/lib/systemd/system/'):
        for prefix in prefixes:
            sub=path_in(root,directory+prefix)
            if os.path.lexists(sub):
                require(not sub.is_symlink() and sub.is_dir(),'indirect override')
                found.update(sub.glob('*.conf'))
    require(found==allowed,'unreviewed boot confirmation rule')
    if staged:
        content(path_in(root,HOLD),hashlib.sha256(plan['profile']['files'][HOLD].encode()).hexdigest())

def preflight(root,plan):
    check_root(root)
    check_trial_hold(root,plan,False)
    p=plan['profile']
    for key,h in (plan['payload_sha256']|plan['required_targets']).items():
        content(path_in(root,key),h)
    for key,target in p['remove_if_equal'].items():link(path_in(root,key),target)
    for key in ['/apex','/vendor','/system']:link(path_in(root,key),'/android'+key)
    link(path_in(root,'/etc/systemd/system/quota_nld.service'),'/dev/null')
    for key in p['mkdir']:
        path=path_in(root,key)
        if os.path.lexists(path):
            require(not path.is_symlink() and path.is_dir() and not any(path.iterdir()),'occupied mountpoint')
    for key in list(p['mask'])+list(p['wants'])+list(p['omit'])+list(p['files']):
        path=path_in(root,key)
        if key=='/etc/ssu/ssu.ini':continue
        if key=='/etc/fstab' and os.path.lexists(path):
            content(path,hashlib.sha256(b'').hexdigest())
            continue
        require(not os.path.lexists(path),'existing '+key)
    for key in ('/etc/systemd/system/sshd@.service','/etc/systemd/system/sshd.service.wants'):
        require(not os.path.lexists(path_in(root,key)),'custom SSH configuration')
def validate(root,plan):
    check_root(root)
    check_trial_hold(root,plan,True)
    p=plan['profile']
    for key,txt in p['files'].items():
        dest=path_in(root,key)
        content(dest,hashlib.sha256(txt.encode()).hexdigest())
        require(stat.S_IMODE(dest.stat().st_mode)==0o644,'mode '+key)
    for key,target in (p['wants']|p['mask']).items():
        link(path_in(root,key),target)
        if target!='/dev/null':content(path_in(root,target),plan['required_targets'][target])
    for key in list(p['remove_if_equal'])+list(p['omit']):
        require(not os.path.lexists(path_in(root,key)),key)
    for key in p['mkdir']:
        dest=path_in(root,key)
        require(dest.is_dir() and not dest.is_symlink() and not any(dest.iterdir()),key)
    for key,h in plan['payload_sha256'].items():
        if key!='/etc/ssu/ssu.ini':content(path_in(root,key),h)
    link(path_in(root,'/etc/systemd/system/quota_nld.service'),'/dev/null')

def stage(root,blob,stop_at=None):
    return _apply(root,load(blob),stop_at)

def stage_trial9(root,blob,stop_at=None):
    """Explicit volatile-root profile. Never use the two-volume fstab here."""
    require(hashlib.sha256(blob).hexdigest()==TRIAL9,'wrong trial profile')
    plan=json.loads(blob)
    check_root(root)
    for base in (ETC, '/usr/lib/systemd/system/', '/usr/local/lib/systemd/system/', '/etc/systemd/system.control/'):
        for unit in ('home.automount','home.mount'):
            require(not os.path.lexists(path_in(root,base+unit)), 'home override')
    require(not any(s.strip() and not s.lstrip().startswith('#')
                    for s in plan['profile']['files']['/etc/fstab'].splitlines()),'mount outside trial')
    return _apply(root,plan,stop_at)

def _apply(root,plan,stop_at):
    preflight(root,plan)
    p=plan['profile']
    undo=[]
    def restore():
        for func,args in reversed(undo):func(*args)
        preflight(root,plan)
    def tick():
        if stop_at is not None and len(undo)==stop_at:raise InterruptedError('injected stop')
    def directory(dest):
        if dest==root:return
        if os.path.lexists(dest):
            require(dest.is_dir() and not dest.is_symlink(),'unsafe parent')
            return
        directory(dest.parent)
        dest.mkdir(mode=0o755)
        undo.append((dest.rmdir,()))
        dest.chmod(0o755)
        tick()
    def write(dest,text,mode,uid,gid):
        with dest.open('xb') as f:
            f.write(text)
            if os.geteuid()==0:os.fchown(f.fileno(),uid,gid)
            os.fchmod(f.fileno(),mode)
    def replace(dest,text,mode,uid,gid):
        if os.path.lexists(dest):dest.unlink()
        write(dest,text,mode,uid,gid)
    try:
        for key in p['mkdir']:directory(path_in(root,key))
        for key,data in p['files'].items():
            dest=path_in(root,key)
            directory(dest.parent)
            if dest.exists():
                st=dest.stat()
                undo.append((replace,(dest,dest.read_bytes(),stat.S_IMODE(st.st_mode),st.st_uid,st.st_gid)))
                dest.unlink()
            else:undo.append((dest.unlink,(True,)))
            write(dest,data.encode(),0o644,0,0)
            tick()
        for key,target in p['remove_if_equal'].items():
            dest=path_in(root,key)
            dest.unlink()
            undo.append((dest.symlink_to,(target,)))
            tick()
        for key,target in (p['wants']|p['mask']).items():
            dest=path_in(root,key)
            directory(dest.parent)
            dest.symlink_to(target)
            undo.append((dest.unlink,()))
            tick()
        validate(root,plan)
    except BaseException:
        restore()
        raise
    return restore,len(undo)

