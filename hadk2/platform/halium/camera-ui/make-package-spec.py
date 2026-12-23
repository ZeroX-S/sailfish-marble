#!/usr/bin/env python3
"""Repackage verified owned files; preserve original requirements and file attrs.

The rollback is reconstructed from byte-verified installed files, not represented
as an original signed vendor RPM. Only the five documented QML files may change.
"""
import argparse,hashlib,shlex,stat
from pathlib import Path
p=argparse.ArgumentParser();p.add_argument('snapshot',type=Path);p.add_argument('output',type=Path);a=p.parse_args()
root=a.snapshot;out=a.output;out.mkdir(parents=True,exist_ok=True)
files=[x.split('|') for x in (root/'base-files.txt').read_text().splitlines()]
assert len(files)==65
for line in (root/'base-dump.txt').read_text().splitlines():
 bits=shlex.split(line);name,size,mtime,digest=bits[:4]
 file=root/'base-root'/name.lstrip('/')
 if file.is_file():
  assert file.stat().st_size==int(size)
  assert hashlib.sha256(file.read_bytes()).hexdigest()==digest,name
changed=[]
for fields in files:
 path,flags,mode,user,group,link,caps=fields
 assert user==group=='root' and caps=='(none)' and flags in ('0','128') and not link
 old=root/'base-root'/path.lstrip('/');new=root/'payload'/path.lstrip('/')
 if old.is_file() and old.read_bytes()!=new.read_bytes():changed.append(path)
assert set(changed)=={'/usr/lib64/qt5/qml/com/jolla/camera/'+x for x in ['capture/CaptureView.qml','capture/CaptureOverlay.qml','capture/ZoomIndicator.qml','settings/CameraDeviceToggle.qml','settings/SettingsOverlay.qml']}
requires=[x for x in (root/'base-requires.txt').read_text().splitlines() if not x.startswith('rpmlib(')]
provides=[x for x in (root/'base-provides.txt').read_text().splitlines() if not x.startswith(('jolla-camera =','jolla-camera(aarch-64) ='))]
post=(root/'base-scripts.txt').read_text();assert post.startswith('postinstall scriptlet (using /bin/sh):\n');post=post.split('\n',1)[1]
for variant,release,payload in [('rollback','1.13.1.jolla','base-root'),('unified','1.13.1.jolla.marble4','payload')]:
 spec='''Name: jolla-camera
Version: 1.3.19
Release: RELEASE
Summary: Jolla Camera application with Marble unified rear zoom
License: BSD-3-Clause
URL: https://github.com/sailfishos/jolla-camera
Vendor: meego
BuildArch: aarch64
AutoReqProv: no
%global __os_install_post %{nil}
%global debug_package %{nil}
%global _build_id_links none
%global _binary_payload w2.xzdio
'''.replace('RELEASE',release)
 spec+=''.join('Requires: '+x+'\n' for x in requires)
 spec+=''.join('Provides: '+x+'\n' for x in provides)
 if variant=='unified':spec+='Provides: jolla-camera = 1.3.19-1.13.1.jolla\n' # Unchanged binary ABI; the camera adaptation pins this capability.
 spec+='\n%description\nJolla Camera with the Marble rear zoom UI. Original binaries, desktop entries\nand dependencies are preserved.\n\n%install\nmkdir -p %{buildroot}\ncp -a %{_sourcedir}/'+payload+'/. %{buildroot}/\n\n%post\n'+post+'\n%files\n%defattr(-,root,root,-)\n'
 for path,flags,mode,user,group,link,caps in files:
  prefix='%dir ' if stat.S_ISDIR(int(mode,8)) else '%license ' if flags=='128' else ''
  spec+=prefix+path+'\n'
 if variant=='rollback':spec=spec.replace(' with Marble unified rear zoom',' (reconstructed rollback)').replace('Jolla Camera with the Marble rear zoom UI.','Unmodified, byte-verified Jolla Camera payload reconstructed for local rollback.')
 (out/(variant+'.spec')).write_text(spec)
print('camera_package_specs=ready|owned_paths=65|changed_qml=5|rollback=verified-reconstructed-payload')
