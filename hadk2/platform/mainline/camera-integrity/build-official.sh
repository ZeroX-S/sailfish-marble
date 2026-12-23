#!/bin/bash
export COPYFILE_DISABLE=1
# Reconstruct the already deployed official-LVM camera payload from release 56.5.
# Do not restore the development-target link on a multi-user.target system.
set -euo pipefail
export LC_ALL=C
umask 022
[ "$(uname -m)" = aarch64 ]
old=$(realpath -e "$1")
spec=$(realpath -e "$2")
out=$(realpath -m "$3")
[ ! -e "$out" ]
printf '%s  %s\n' \
 579be024ddcbe2257c1d2aa63abc0687484bee90a2f52344e009ffd757a5e9f4 "$old" \
 43b787716a8ab54aa9c9740c0d9fd842b5c928ba4cda1bf61abc1f6e20147b6b "$spec" |sha256sum -c -
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
cd "$tmp"
mkdir old payload
(rpm2cpio "$old" | (cd old; cpio -idm --quiet --no-absolute-filenames))
cp -a old/. payload/
python3 - "$spec" <<'PY'
from pathlib import Path
import re,hashlib,sys
base=Path('payload/usr/share/marble-halium/camera')
script=base/'phone-android-camera3.sh'
manifest=base/'SHA256SUMS'
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
s=script.read_text()
s,n=re.subn(r'(?m)^case "\$\(cat /marble-net/mainline-identity\)" in\n[\s\S]*?^esac\n','test -f /run/marble-hardware\n',s)
assert n==1
script.write_text(s.replace('[ -s /marble-net/sidecar-root ]\n','').replace('/marble-net/.watchdog/busybox','/usr/libexec/marble-official/busybox'))
assert sha(script)=='a586abe6a9311b89c2e49a4528c2c6d9fba8bf2057c102f072febd63291197e4'
m,n=re.subn(r'(?m)^[a-f0-9]{64}  \./phone-android-camera3.sh$',sha(script)+'  ./phone-android-camera3.sh',manifest.read_text())
assert n==1
manifest.write_text(m)
manifest.chmod(0o600)
assert sha(manifest)=='fbf96b8fd1291345dabb6921ae8d4847cddfe6c12a587353b4dc62977558de6d'
link=Path('payload/usr/lib/systemd/system/marble-halium-development.target.wants/marble-halium-camera.service')
assert link.is_symlink() and str(link.readlink())=='../marble-halium-camera.service'
link.unlink()
link.parent.rmdir()
template=Path(sys.argv[1]).read_text()
spec=template[:template.index('Source0:')]+template[template.index('ExclusiveArch:'):template.index('%prep')]
spec=spec.replace('Conflicts: gstreamer1.0-droid','Requires: adaptation-marble-halium-official-std >= 0.1-19\nConflicts: gstreamer1.0-droid')
spec=spec.replace('%global __strip /bin/true','%global __os_install_post %{nil}')
spec+='%install\ncp -a %{_sourcedir}/payload/. %{buildroot}/\n\n'
spec+=template[template.index('%post -p'):].replace('%license COPYING.gstreamer-droid','%dir /usr/share/licenses/adaptation-marble-halium-camera-0.1\n%license /usr/share/licenses/adaptation-marble-halium-camera-0.1/COPYING.gstreamer-droid').replace('%{_unitdir}/marble-halium-development.target.wants/marble-halium-camera.service\n','')
Path('camera.spec').write_text(spec)
PY
sh -n payload/usr/share/marble-halium/camera/phone-android-camera3.sh
(cd payload/usr/share/marble-halium/camera;sha256sum -c --quiet SHA256SUMS)
rpmbuild --target aarch64 -bb --define "_topdir $tmp/rpmbuild" --define "_sourcedir $tmp" --define '_unitdir /usr/lib/systemd/system' --define '_build_id_links none' --define 'marble_camera_release 56.5.1' camera.spec
rpm=$tmp/rpmbuild/RPMS/aarch64/adaptation-marble-halium-camera-0.1-56.5.1.aarch64.rpm
rpm -K --nosignature "$rpm"
for f in --conflicts --scripts --triggers;do diff -u <(rpm -qp "$f" "$old") <(rpm -qp "$f" "$rpm");done
diff -u <(rpm -qpR "$old"|sort) <(rpm -qpR "$rpm"|grep -v '^adaptation-marble-halium-official-std >= 0.1-19$'|sort)
python3 - "$old" "$rpm" <<'PY'
import sys,subprocess,hashlib,json
from pathlib import Path
def read(p):
 fmt='[%{FILENAMES}|%{FILEMODES}|%{FILEUSERNAME}|%{FILEGROUPNAME}|%{FILEDIGESTS}|%{FILELINKTOS}|%{FILEFLAGS}\n]'
 return {x[0]:x[1:] for l in subprocess.check_output(['rpm','-qp','--qf',fmt,p],text=True).splitlines() if (x:=l.split('|'))}
a,b=map(read,sys.argv[1:])
diff=sorted(k for k in a if a[k]!=b.get(k))
assert diff==['/usr/lib/systemd/system/marble-halium-development.target.wants/marble-halium-camera.service','/usr/share/marble-halium/camera/SHA256SUMS','/usr/share/marble-halium/camera/phone-android-camera3.sh'] and not set(b)-set(a),diff
assert int(b[diff[1]][0])==0o100600 and int(b[diff[2]][0])==0o100755
print(len(b),'paths retained. Reconciled',diff)
Path('review.json').write_text(json.dumps(dict(old=hashlib.sha256(Path(sys.argv[1]).read_bytes()).hexdigest(),new=hashlib.sha256(Path(sys.argv[2]).read_bytes()).hexdigest(),changed=diff,preserved_count=len(a)-len(diff),files=b),indent=2)+'\n')
PY
mkdir "$out"
cp "$rpm" review.json camera.spec "$out/"
sha256sum "$rpm"
