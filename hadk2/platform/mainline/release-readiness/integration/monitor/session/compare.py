#!/usr/bin/env python3
"""Run the historical policy and board acceptance logic in its own import path."""
from pathlib import Path
import sys,json,hashlib
here=Path(__file__).resolve().parent
delivery=here.parents[1]/'android-init/delivery'
sys.path.insert(0,str(delivery))
if hashlib.sha256((delivery/'audit.py').read_bytes()).hexdigest()!='eb57f575533fdb3d931d37431e4a968d63093a5d83d22a15408faede82a466fe':
    raise ValueError('old receipt verifier')
import runpy
previous=runpy.run_path(str(delivery/'audit.py'))
replay,negative,phone,procs=(previous[k] for k in ('replay','negative','phone','procs'))
if __name__=='__main__':
    d=Path(sys.argv[1]).resolve()
    log=(d/'joint1/run.log').read_text()
    absent=(d/'absent').read_text().splitlines()
    before=(d/'observer-prejoint-20261219-123323.log').read_text()
    after=(d/sys.argv[2]).read_text()
    print(json.dumps(dict(assembly=replay(log,absent),test_cases=negative(log,absent),post=phone(after,procs(before))),sort_keys=True,indent=2))
