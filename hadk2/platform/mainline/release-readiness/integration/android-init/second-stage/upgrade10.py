#!/usr/bin/env python3
"""Repeat the full installation, also testing the real v9 <-> v10 transition."""
from pathlib import Path
import sys,os,subprocess,re
import first10
from first10 import need,checked,edit,sha,here,original,assemble,use
from transaction import V9
def generation(d):
    cmd,items=first10.generation(d)
    prior=sha(items.pop('SHA256SUMS'))
    case=original(d)/'case9'
    items['nine.tsv']=checked(case/'installed.tsv','7aa70abe189484988a45c4ea99fc0807e85b1bec47efb4d1e2dac07883c658b0')
    sums=checked(case/'SHA256SUMS','75c87547faca6f70e4111bd20b9e734f177447a3d2d0e418a1f4cfda0766ff09')
    pin,=[ln.split()[0] for ln in sums.decode().splitlines() if ln.endswith('  installed.digests')]
    items['nine.digests']=checked(case/'installed.digests',pin)
    items['previous/policy9.rpm']=checked(d.parent/'init-runtime-20261219/pack1/policy.rpm',V9)
    items['previous.sha256']+=(V9+'  policy9.rpm\n').encode()
    marker=b'probe_state initial installed\n'
    items['roundtrip.sh']=edit(items['roundtrip.sh'],marker,marker+(here/'switch.inc').read_bytes())
    active=b'\n'.join(line for line in items['roundtrip.sh'].splitlines() if not line.lstrip().startswith(b'#'))
    need(not any(t in active for t in (b'--nodeps',b'--notriggers',b'--noscripts',b'--replacepkgs')),'package checks')
    subprocess.run(['sh','-n'],input=items['roundtrip.sh'],check=True)
    items['SHA256SUMS']=assemble.sha_lines(items)
    cmd=edit(cmd,prior,sha(items['SHA256SUMS']))
    subprocess.run(['sh','-n'],input=cmd.encode(),check=True)
    return cmd,items
if __name__=='__main__':
    os.umask(0o077)
    d=Path(sys.argv[1]).resolve()
    setup=generation(d)
    if len(sys.argv)==2:print(sha(setup[0].encode()),sha(setup[1]['SHA256SUMS']))
    else:
        need(sys.argv[2]=='--tmpfs' and len(sys.argv)==5 and re.fullmatch('case[0-9]+',sys.argv[3]),'mode')
        need(setup[1]['storage-init']==(d/'first10/storage-init').read_bytes(),'exact init')
        with use(assemble,generated=lambda root,mode:setup):
            sys.exit(assemble.run(d,'combined',sys.argv[3],Path(sys.argv[4])))
