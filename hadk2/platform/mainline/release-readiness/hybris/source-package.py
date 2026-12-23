"""Assemble the stock Sailfish libhybris package sources with the link fix.

Both pinned tarball inputs must be present in the provided directory.
Never replaces an installed package and never changes the vendor library.
"""
import hashlib,io,sys,shutil,tarfile
from pathlib import Path
here=Path(__file__).resolve().parent
refs=Path(sys.argv[1])
out=Path(sys.argv[2])
patch=here/'0001-platformcommon-link-gralloc.patch'
ver='0.0.5.58'
root='libhybris-'+ver
sub='libhybris-02f9f62678ba2902d5fc0a180e0526525cca0a3b'
def check(p,expected):
    if hashlib.sha256(p.read_bytes()).hexdigest()!=expected:raise ValueError(p)
    return p
archive=check(refs/(root+'.tar.gz'),'69fc6ec354401c0db4ed2c12b8ee2fb088d9cbf219a4767b722559ab3f1a70ce')
upstream=check(refs/'upstream.tgz','b3c890653a3aac772fa6c56d1728622d16565e03b283347176905da71520b3fc')
check(patch,'e1cee1de2cd1ee0d3220ccce8dbb298cff0ba197b802a4d7fa2a45330fb93633')
with tarfile.open(archive) as t:
    spec=t.extractfile(root+'/rpm/libhybris.spec').read()
if hashlib.sha256(spec).hexdigest()!='4a3928e30062725ed7515ba3e3f7a81880b66caa130cdf4981ebd3e2a4493ef1':
    sys.exit('unmatched distribution spec')
spec=spec.decode()
def swap(a,b):
    global spec
    if spec.count(a)!=1:raise ValueError(a)
    spec=spec.replace(a,b)
swap('Version:   0.0.0','Version:   '+ver)
swap('Release:   1%{?dist}','Release:   1.marble1%{?dist}')
swap('BuildRequires: libtool',f'Patch0:    {patch.name}\nBuildRequires: binutils\nBuildRequires: libtool')
swap('%autosetup -n','%autosetup -p1 -n')
swap('%post -p /sbin/ldconfig','''%check
set -eu
lib=%{buildroot}%{_libdir}/libhybris-platformcommon.so.1
LC_ALL=C readelf -d "$lib" | grep -F '(NEEDED)' | grep -Fq '[libgralloc.so.1]'
LC_ALL=C readelf -d "$lib" | grep -F '(SONAME)' | grep -Fq '[libhybris-platformcommon.so.1]'
for symbol in allocate import_buffer lock release unlock; do
    nm -D --defined-only %{buildroot}%{_libdir}/libgralloc.so.1 | grep -q " hybris_gralloc_${symbol}$"
done

%post -p /sbin/ldconfig''')
out.mkdir(parents=True,exist_ok=False)
(out/'libhybris.spec').write_text(spec)
shutil.copyfile(patch,out/patch.name)
with tarfile.open(upstream) as original,tarfile.open(out/(root+'.tar.bz2'),'w:bz2',format=tarfile.GNU_FORMAT) as target:
    for entry in original:
        if entry.name!=sub and not entry.name.startswith(sub+'/'): raise ValueError(entry.name)
        stream=original.extractfile(entry) if entry.isfile() else None
        entry.name=root+'/libhybris'+entry.name[len(sub):]
        entry.uid=entry.gid=0
        entry.uname=entry.gname='root'
        entry.mtime=1774483200
        target.addfile(entry,stream)
print('spec=prepared|version='+ver+'|release=1.marble1|submodule='+sub)
