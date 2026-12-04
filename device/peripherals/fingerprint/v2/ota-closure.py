"""Resolve the OTA service and dlopen roots using the runner's library search order."""
from pathlib import Path
import hashlib
import re
import subprocess
import sys

ota = Path(sys.argv[1])
paths = ('vendor/lib64', 'system/system/lib64/bootstrap', 'system/system/lib64', 'system_ext/lib64')
queue = ['vendor/bin/hw/android.hardware.biometrics.fingerprint-service.xiaomi',
         'vendor/lib64/hw/fingerprint.goodix.default.so', 'system/system/bin/bootstrap/linker64',
         'system/system/lib64/ld-android.so', 'system/system/lib64/libvndksupport.so']
queue += ['vendor/bin/hw/android.hardware.gatekeeper@1.0-service-qti',
          'vendor/lib64/hw/android.hardware.gatekeeper@1.0-impl-qti.so', 'vendor/bin/qseecomd']
# qseecomd loads listener DSOs by basename. Include the entries present in this OTA.
queue += ['vendor/lib64/' + lib for lib in
          ('librpmb.so', 'libssd.so', 'libspl.so', 'libdrmfs.so', 'libdrmtime.so',
           'libGPreqcancel.so', 'libops.so', 'libqisl.so', 'libsecureui.so')
          if (ota / 'vendor/lib64' / lib).is_file()]
seen = set()
while queue:
    name = queue.pop()
    if name in seen:
        continue
    src = ota / name
    assert src.is_file() and not src.is_symlink(), src
    seen.add(name)
    elf = subprocess.check_output(['readelf','-d',src], text=True)
    for lib in re.findall(r'\(NEEDED\).*?\[(.*?)\]', elf):
        for directory in (('system/system/lib64',) if lib == 'libbinder.so' else paths):
            candidate = ota / directory / lib
            if candidate.is_file() and not candidate.is_symlink():
                queue.append(str(candidate.relative_to(ota)))
                break
        else:
            raise ValueError((src, lib))
seen.add('vendor/etc/gpfspath_oem_config.xml')
for name in sorted(seen):
    print(hashlib.sha256((ota/name).read_bytes()).hexdigest(), '', name)

