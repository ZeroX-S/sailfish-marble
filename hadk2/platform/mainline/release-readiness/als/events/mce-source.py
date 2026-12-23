#!/usr/bin/env python3
"""Assemble the pinned MCE inputs with the existing scale patch unchanged."""
from pathlib import Path
from headers import check,digest,select,mce_names
import tarfile,subprocess,re,os,sys,json
here=Path(__file__).resolve().parent
PATCHED={
    'event-input.c':'b0bdca1c0e322084cd80daa78cc6bb1a9576c972241c219013daa8bff95ef67a',
    'multitouch.c':'fcefea3fb059131c86b1c4938deb0ed86caf743d1ece505572c2e46118d6bc32',
    'multitouch.h':'1f540b263f3ea0216bd1ddad7cc42acecea7522c8b96f2585004a0a614d73c9e',
    'mce-sensorfw.c':'e2aadf308b1a961dc0fb4f539a1161ad04cf30a1258ef1a4325a9e38d6427085',
}

def inputs(d,dest):
    ref=d.parent/'adaptation-rc1-20261218/ref/mce.tar.gz'
    check(digest(ref)=='13f982623330f9bd2dc04be749d7654a610dd0d191018a330277514495ee4475','MCE source')
    source=dest/'mce-source';source.mkdir()
    with tarfile.open(ref,'r:gz') as tar:
        for member in tar:
            if not member.isreg() or not member.name.startswith('mce-1.122.7/'):continue
            name=member.name.split('/',1)[1]
            if not re.fullmatch(r'(?:(?:modules|systemui)/)?[a-zA-Z0-9._-]+[.](?:c|h|inc)|Makefile',name):continue
            if name.startswith('modules/') and not name.endswith('.h'):continue
            target=source/name;target.parent.mkdir(exist_ok=True,parents=True)
            target.write_bytes(tar.extractfile(member).read())
    legacy=d.parent/'release-official-lvm2-v5'
    patch=legacy/'wave11a-mce-1.122.7-per-device-touch-scale.patch'
    test=legacy/'wave11a-mce-touch-scale-check.c'
    check(digest(patch)=='82ddce983ae91a4a8513befba4b9a884ff5de20df1d4efc83b6efbc486828d40' and
          digest(test)=='a0c3cbf3c6d2a33a777fa309abd5f5f79fe8baa8116c773e549eeacdc269aac6','touch')
    (source/'touch-check.c').write_bytes(test.read_bytes())
    # A git-format patch in an ignored subdirectory of the parent checkout
    # can be skipped with exit code zero. Treat only the extracted tree as cwd.
    env={'PATH':os.environ['PATH'],'LC_ALL':'C','GIT_CEILING_DIRECTORIES':str(source.parent.resolve())}
    subprocess.run(['git','apply','--whitespace=nowarn',patch,here/'first-timestamp.patch'],cwd=source,env=env,check=True)
    for name,pin in PATCHED.items():check(digest(source/name)==pin,'patch output '+name)
    check(digest(source/'systemui/dbus-names.h')=='73bd87da74ab6cc54982353a76dc912bb0e264dc3f52e53e6815a26d9d030ca7','SystemUI header')
    dbus=d.parent/'mtp-20261219/upstream/dbus-gmain'
    (source/'dbus-gmain').mkdir()
    for name,h in [('dbus-gmain.c','277637a9ccbd70de1812f0b515792ae8bc4d35469a799f63fb1b49d6f2395179'),
                   ('dbus-gmain.h','04395c3c9ab75ce6ec0c6c96ca8e3cf6c81a3a5943b8d2a3736e8f9e6495b1bd')]:
        check(digest(dbus/name)==h,name)
        (source/'dbus-gmain'/name).write_bytes((dbus/name).read_bytes())
    files=['mce.c']+re.findall(r'^MCE_CORE\s*\+=\s*(\S+[.]c)$',(source/'Makefile').read_text(),re.M)
    files=[s.replace('$(DBUS_GMAIN_DIR)','dbus-gmain') for s in files]
    check(len(files)==len(set(files)) and all((source/p).is_file() for p in files) and
          set(['multitouch.c','mce-sensorfw.c','mce-hybris.c','libwakelock.c','dbus-gmain/dbus-gmain.c'])<=set(files),'MCE core list')
    (source/'core.lst').write_text('\n'.join(files)+'\n')
    out={'source/'+str(f.relative_to(source)):f for f in source.rglob('*') if f.is_file()}
    # The inventory was resolved from the signed Jolla primary index at fetch
    # time. Reuse the pinned inventory offline, without expanding XML at build.
    inv=d/'mce-headers.json'
    check(digest(inv)=='8c33bc6c54b59266af00f200e9721543a824aa65e02701b419ed2e3e4225b0ba','MCE development inputs')
    data=json.loads(inv.read_text())
    check(set(data)==mce_names,'MCE header set')
    for rec in data.values():
        f=d/'headers'/rec['file']
        check(not f.is_symlink() and f.is_file() and f.stat().st_size==rec['size'] and digest(f)==rec['sha256'],f)
        out['tools/'+f.name]=f
    return out
if __name__=='__main__':
    os.umask(0o077)
    check(len(sys.argv)==3 and sys.argv[2]=='--fetch','usage: WORK_DIR --fetch')
    d=Path(sys.argv[1]);print(json.dumps(select(d,True,mce_names),indent=2,sort_keys=True))
