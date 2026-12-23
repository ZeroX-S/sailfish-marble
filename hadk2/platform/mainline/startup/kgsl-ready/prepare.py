#!/usr/bin/env python3
"""Produce a narrowly modified copy of the pinned standard-19 startup helpers."""
import hashlib
import sys
from pathlib import Path

src, dest = map(Path, sys.argv[1:])
files = {
    'prepare-sidecar-hwc2-lxc.sh':'479def43865ac1788404c7f76720f4644182c6f5dc86b70b9a7067845e8b58eb',
    'probe-phone-kgsl.sh':'57c1ba78a8f4b8c216f59e32e49871e51b68d5ef2d5de410383385b51d677373',
}
old = '/usr/libexec/marble-official/marble-halium-hwc2/probe-phone-kgsl.sh'
new = '/usr/libexec/marble-kgsl-ready/probe-phone-kgsl.sh'
marker = '"$busybox" timeout -k 2 20 "$bundle/probe-device" || fail device-ioctl'
wait = '''if ! "$busybox" timeout -k 1 2 /usr/libexec/marble-kgsl-ready/wait-gpu-ready.sh; then
    printf '%s\\n' 'marble_kgsl_wait=unconfirmed|next=original-probe' >&2
fi
'''
result={}
for name, digest in files.items():
    raw=(src/name).read_bytes()
    if hashlib.sha256(raw).hexdigest()!=digest:
        raise SystemExit('unexpected input: '+name)
    text=raw.decode()
    before,after=(old,new) if name.startswith('prepare-') else (marker,wait+marker)
    if text.count(before)!=1:
        raise SystemExit('ambiguous patch: '+name)
    result[name]=text.replace(before,after)
dest.mkdir(parents=True,exist_ok=False)
dest.chmod(0o755)
for name,text in result.items():
    p=dest/name
    p.write_text(text)
    p.chmod(0o755)
