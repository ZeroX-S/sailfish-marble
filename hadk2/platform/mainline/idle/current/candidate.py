"""Build a reviewable kernel diff and test the exact polling logic outside the kernel."""
import os, sys, json, subprocess, tempfile
from pathlib import Path
from inputs import sha,need

HERE=Path(__file__).resolve().parent
K='drivers/net/wireless/ath/ath11k/'
PATCH=HERE/'0001-marble-ath11k-idle.patch'
def baseline(d):
    table=(d/'source.json').read_bytes()
    need(sha(table)=='ffdff04d414a2648a57c6d6a8ea71d98137f17dbd0bdf2a482ebb61574c67281','driver files')
    tree={}
    for k,h in json.loads(table)['files'].items():
        raw=(d/'ath11k'/k).read_bytes()
        need(sha(raw)==h,k)
        tree[k]=raw.decode()
    return tree

def verify(d):
    old=baseline(d)
    patch=PATCH.read_bytes()
    need(sha(patch)=='2daef9e17be4ed84d87eea71a8e9c6987d89936571f02ca3c840c0c39a6b6d02','candidate')
    new={}
    with tempfile.TemporaryDirectory(dir=d) as root:
        dst=Path(root)/K;dst.mkdir(parents=True)
        keys=('core.h','dp_rx.c','mac.c')
        for k in keys:(dst/k).write_text(old[k])
        for args in ([],['-R']):
            subprocess.run(['git','apply','--whitespace=error',*args,'-'],cwd=root,input=patch,env={**os.environ,'GIT_CEILING_DIRECTORIES':str(d)},check=True)
            for k in keys:
                body=(dst/k).read_text()
                if args:need(body==old[k],k)
                else:new[k]=body
    info=dict(source={k:sha(old[k].encode()) for k in new},changed={k:sha(raw.encode()) for k,raw in new.items()},
              patch=sha(patch),exact_reverse=True,default_enabled=False,installed=False)
    return old,new,info
if __name__=='__main__':
    os.umask(0o077)
    print(json.dumps(verify(Path(sys.argv[1]).resolve())[2],sort_keys=True,indent=2))
