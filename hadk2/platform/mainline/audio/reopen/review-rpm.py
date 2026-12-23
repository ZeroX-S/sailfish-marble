#!/usr/bin/env python3
"""Verify the precise native10 to native11 RPM delta, including ownership and modes."""
import hashlib
import json
from pathlib import Path
import subprocess
import sys

old, new, root = map(Path, sys.argv[1:])

def query(pkg, *args):
    return subprocess.check_output(['rpm','-qp',*args,pkg], text=True)

def inventory(pkg):
    fmt = '[%{FILENAMES}|%{FILEMODES}|%{FILEUSERNAME}|%{FILEGROUPNAME}|%{FILEDIGESTS}\n]'
    return {k: (int(mode),u,g,d) for k, mode, u, g, d in
            (line.split('|') for line in query(pkg,'--qf',fmt).splitlines())}

def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()

a, b = inventory(old), inventory(new)
identity = query(new,'--qf','%{NEVRA}')
assert identity == 'adaptation-marble-native-aw88263s-0.1-11.aarch64'
base = '/usr/share/marble-native-aw88263s/'
provider = base+'q6prm-clocks.ko'
dai=base+'q6apm-lpass-dais.ko'
codec=base+'snd-soc-aw88261.ko'
assert set(a) == set(b)
assert a[codec][-1] == '297b96b5b8bca3e734c7ffba0fd6d44186fadb5a57e77df9dc80835ec4c6ddca'
changed = sorted(k for k in a if a[k]!=b[k])
assert changed == ['/usr/libexec/marble-native-aw88263s/prepare-audio.sh', base+'SHA256SUMS', codec], changed
assert all(a[k][:3]==b[k][:3] for k in a)
assert b[codec][:3] == b[dai][:3] == b[provider][:3] == (0o100644,'root','root')
for k,(mode, user, group, d) in b.items():
    if d:
        assert digest(root/k[1:]) == d, k
for arg in ['--requires','--scripts','--triggers']:
    assert query(old,arg)==query(new,arg), arg
print(json.dumps(dict(identity=identity, previous=digest(old), sha256=digest(new), provider_sha256=b[provider][-1],
                      added=[],core_sha256=b[base+'snd-q6apm.ko'][-1],codec_sha256=b[codec][-1], dais_sha256=b[dai][-1], changed=changed, preserved=sorted(k for k in a if k not in changed),
                      scripts_dependencies_and_triggers_preserved=True, files=b),indent=2))
