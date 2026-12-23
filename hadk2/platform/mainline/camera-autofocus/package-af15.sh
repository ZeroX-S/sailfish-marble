#!/bin/bash
# Keep the deployed IPA binary when packaging the modified AF implementation.
set -euo pipefail
export LC_ALL=C
here=$(cd "$(dirname "$0")" && pwd)
old=$(realpath -e "$1"); src=$(realpath -e "$2"); build=$(realpath -e "$3"); dest=$(realpath -m "$4")
[ ! -e "$dest" ]
printf '%s  %s\n' aa23843be695e455a3a6b06baeeb25f414b9c33eed1956c37dbaf3562472067a "$old" |sha256sum -c -
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
cd "$tmp"
mkdir old new
rpm2cpio "$old" | (cd old;cpio -idm --quiet --no-absolute-filenames)
root=old/usr/libexec/marble-native-camera-hal
ab=staged/src
mkdir -p "$ab"/{ipa/softisp,android,libcamera/base,libcamera/proxy/worker}
for rel in libcamera/base/libcamera-base.so libcamera/libcamera.so libcamera/proxy/worker/softisp_ipa_proxy android/libcamera-hal.so; do
    cp -p "$build/src/$rel" "$ab/$rel"
done
ipa=$ab/ipa/softisp/ipa_softisp.so
cp -p "$root/runtime/lib64/libcamera/ipa/ipa_softisp.so" "$ipa"
"$src/src/ipa/ipa-sign.sh" "$build/src/ipa-priv-key.pem" "$ipa" "$ipa.sign"
openssl pkey -in "$build/src/ipa-priv-key.pem" -pubout -out local-public.pem
openssl dgst -sha256 -verify local-public.pem -signature "$ipa.sign" "$ipa"
bash "$here/build-hal-rpm.sh" staged "$root" pkg "$root/runtime/modules/ov64b40.ko" 15 "$root/gstreamer-1.0/libgstdroid.so"
rpm=$(realpath pkg/*.rpm)
for arg in -l --scripts --requires --triggers --conflicts; do
    diff -u <(rpm -qp "$arg" "$old") <(rpm -qp "$arg" "$rpm")
done
fmt='[%{FILENAMES} %{FILEMODES} %{FILEUSERNAME} %{FILEGROUPNAME} %{FILEFLAGS} %{FILELINKTOS}\n]'
diff -u <(rpm -qp --qf "$fmt" "$old") <(rpm -qp --qf "$fmt" "$rpm")
rpm2cpio "$rpm" | (cd new;cpio -idm --quiet --no-absolute-filenames)
python3 - "$old" "$rpm" <<'PY'
from pathlib import Path
import hashlib,json,subprocess as sp,sys
sha=lambda p:hashlib.sha256(p.read_bytes()).hexdigest()
def inventory(d):
 return {str(p.relative_to(d)):sha(p) for p in d.rglob('*') if p.is_file()}
def metadata(f):
 return sorted(line.split('Shared library:')[1] for line in sp.check_output(['readelf','-d',f],text=True).splitlines() if 'Shared library:' in line)
old,new=map(Path,('old','new'))
a,b=inventory(old),inventory(new)
assert a.keys()==b.keys()
delta=sorted(p for p in a if a[p]!=b[p])
base='usr/libexec/marble-native-camera-hal/'
lib=base+'runtime/lib64/libcamera.so'
assert delta==sorted([base+'SHA256SUMS',lib,base+'runtime/lib64/libcamera/ipa/ipa_softisp.so.sign']),delta
assert metadata(old/lib)==metadata(new/lib)
def syms(p):
 return {r.split()[-1] for r in sp.check_output(['llvm-nm-19','-D',p],text=True).splitlines() if r.strip()}
prev,cur=syms(old/lib),syms(new/lib)
assert not prev-cur and all('MarbleContrastAf' in s for s in cur-prev)
assert b'marble_af=lock-pending' in (new/lib).read_bytes()
Path('pkg/review.json').write_text(json.dumps(dict(old=sha(Path(sys.argv[1])),new=sha(Path(sys.argv[2])),files=b,changed=delta,additional_symbols=sorted(cur-prev)),indent=2)+'\n')
print('AF15 camera HAL verified, old IPA code and original dependencies retained.')
PY
mkdir -p "$dest"
cp pkg/*.rpm pkg/review.json "$dest"
