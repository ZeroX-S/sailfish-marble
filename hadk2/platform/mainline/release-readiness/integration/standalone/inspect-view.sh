#!/bin/bash
# Optional Linux builder inspection. No systemd, chroot, boot or install call.
# Run only against the recorded root3 and the separately verified extract.
set -euo pipefail
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
umask 077
[[ $# == 1 && $1 == --inspect && $(uname -s) == Linux && $(uname -m) == aarch64 ]] || exit 2
[[ "$PWD" =~ ^/var/tmp/marble-kabi[.][a-zA-Z0-9]+/standalone$ && $(pwd -P) == "$PWD" ]] || exit 2
if [ "$(id -u)" != 0 ];then
 exec sudo -n timeout -k 5 240 unshare --mount --pid --fork --kill-child --net --ipc --uts -- bash "$0" --inspect
fi
[ "$$" = 1 ] && [ -n "$SUDO_UID" ] || exit 3
mount --make-rprivate /
donor=private/partitions
records=private/extract.5rtg4hOr
for name in root3 root3-report "$donor" "$records" "$donor"/{system,vendor,odm};do
 [ -d "$name" ] && [ "$(realpath "$name")" = "$PWD/$name" ] || exit 4
done
[ "$(stat -c %u root3)" = 0 ] && [ "$(stat -c %u "$donor")" = 0 ] || exit 5
sha256sum --strict -c - <<'PIN'
dd66de7a3044ace1324c96cf44e1a4d8507281a5f877cbdd74be023199e2a3bf  root3-report/installed.tsv
dac511751f1c4b982652dd4c1bc1de3aa815dea2ebff308767175cef04b7b74d  root3-report/all.verify
dd6bcd9cef42124b77fe981145be9e1b8cebfe2a2eccc3afbcf83c86a5fe3e00  stage.py
25861ae01cedb3dec2ee691841adebec1de92f3c68aadd7a8bfe4d91d0e6968f  layout.json
85a1aa94821da477464277beb7e26e77938a59d18016cce4467969d81921d02f  defaults.json
a3e2ae1eb62dc2c110383d2a545d20363c3b6ff7c850ce98ad4189756405a025  private/extract.5rtg4hOr/odm.sha256
1da6bf8bda42209bfee1b3e78dd948a45490755297e61d0b19abb6f373a8b582  private/extract.5rtg4hOr/system.sha256
bf5240ea0b57f50e47dfa83b433e2534f37a46b900c0f1ebeaa10deeb76a7422  private/extract.5rtg4hOr/vendor.sha256
PIN
# A private RAM mount holds all overlay filesystem changes. A namespace
# teardown drops both views even if the child process exits early.
work=$(mktemp -d "$PWD/marble-layout.XXXXXXXX")
trap 'rmdir "$work" 2>/dev/null || :' EXIT
mount -t tmpfs -o size=24m,mode=0700,nosuid,nodev,noexec tmpfs "$work"
root=$work/isolated-view
mkdir "$root" "$work/upper" "$work/state"
mount -t overlay -o "nodev,nosuid,noexec,lowerdir=$PWD/root3,upperdir=$work/upper,workdir=$work/state" overlay "$root"
[ "$(findmnt -rn -o FSTYPE --mountpoint "$root")" = overlay ]
cd "$root"
target=var/lib/marble-halium/partitions
[ "$(realpath "$target")" = "$root/$target" ] && [ -d "$target" ]
[ "$(find "$target" -type f -printf '%P\n')" = vendor/firmware/vpu20_4v.mbn ]
[ -z "$(find "$target" ! -type d ! -type f -print -quit)" ]
echo "62660bdf0112255b9f180c9d8479205444206a2899fdb2a1b21b8772e5707365  $target/vendor/firmware/vpu20_4v.mbn"|sha256sum -c -
cd "$work/.."
mount --bind "$donor" "$root/$target"
mount -o remount,bind,ro,nodev,nosuid,noexec "$root/$target"
findmnt -rn -o OPTIONS --mountpoint "$root/$target" |grep -E '(^|,)ro(,|$)'
for tree in system vendor odm;do
 path="$PWD/$records/$tree.sha256"
 (cd "$root/$target/$tree";nice -n 15 sha256sum --strict --quiet -c "$path")
done
python3 -I -B - "$root" <<'PY'
from pathlib import Path
import json,sys,runpy,stat,os,errno,hashlib
api=runpy.run_path('stage.py')
root=Path(sys.argv[1])
blob=Path('layout.json').read_bytes()
expected=json.loads(Path('defaults.json').read_text())
require=api['require'];check=api['content']
spec=api['load'](blob)
path=lambda key:api['path_in'](root,key)
api['preflight'](root,spec)
for key,h in {**spec['boot_files'],**expected['expected_new_root']}.items():check(path(key),h)
for key in ['/usr/lib/systemd/systemd','/lib/ld-linux-aarch64.so.1']:
    require(path(key).stat().st_mode&0o111,key)
for d,uid,gid,mode in [('/var/lib/sailfish-fpd',0,1000,0o770),('/var/lib/sailfish-fpd/templates',1000,1000,0o700)]:
    s=path(d).lstat()
    require(stat.S_ISDIR(s.st_mode) and (s.st_uid,s.st_gid,stat.S_IMODE(s.st_mode))==(uid,gid,mode),d)
require(not any(path('/var/lib/sailfish-fpd/templates').iterdir()),'nonempty template directory')
require(not path('/etc/machine-id').is_symlink() and path('/etc/machine-id').stat().st_size==0,'identity')
for key in ('/usr/sbin/mms-engine','/usr/bin/timed'):
    f=path(key);require(stat.S_ISREG(f.lstat().st_mode),key)
    try:value=os.getxattr(f,'security.capability',follow_symlinks=False)
    except OSError as e:
        if e.errno!=errno.ENODATA:raise
        value=b''
    print('file_caps='+key+'|length='+str(len(value))+'|sha256='+hashlib.sha256(value).hexdigest())
# The installer guards its temporary root with 0700. Only the separate
# disposable overlay receives mountpoint modes for an eventual boot.
for key in ('','dev','run','sys','proc','home'):
    dest=root/key
    require(dest.resolve()==dest and dest.is_dir() and dest.stat().st_uid==0,dest)
    print('source_mode=/'+key+'|value='+oct(stat.S_IMODE(dest.stat().st_mode)))
    dest.chmod(0o755)
undo,count=api['stage'](root,blob)
try:
    api['validate'](root,spec)
    for key,h in spec['boot_files'].items():check(path(key),h)
    require(not os.path.lexists(root/'run/marble-hardware'),'activation')
finally:undo()
print('overlay_reverted=yes|profile_steps='+str(count))
PY
umount "$root/$target"
umount "$root"
umount "$work"
echo 'private_root_preview=checked|target_executed=0|booted=0|physical_install=0'

