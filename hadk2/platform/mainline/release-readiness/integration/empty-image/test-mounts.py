"""Offline mount table negatives. The positive is also tested on the phone."""
from pathlib import Path
import subprocess,json
here=Path(__file__).absolute().parent
def validate():
    base='/run/marble-trial/'
    def mount(text,target):
        result=subprocess.run(['awk','-v','target='+target,'-f',here/'trial-mounts.awk'],input=text.encode(),capture_output=True,timeout=3)
        if result.stdout or result.stderr or result.returncode not in [0,1]:raise ValueError(result)
        return result.returncode
    samples=failures=0
    for target in ('/sysroot','/'):
        tree=f'26 1 0:50 / {target} rw,relatime - overlay overlay rw,lowerdir={base}source/marble-trial9,upperdir={base}memory/upper,workdir={base}memory/work\n'
        run='27 1 0:51 / /run rw,nosuid,nodev - tmpfs tmpfs rw\n'
        home='28 1 252:1 / '+('' if target=='/' else target)+'/home ro - ext4 /dev/dm-1 ro\n'
        ok=tree+run
        if mount(ok,target)!=0:raise ValueError('good shape')
        samples+=1
        tests=[tree,run,ok+home,ok+home.replace('/home ','/home/foo '),ok+tree,ok+run,
               tree.replace(' / ',' /previous ')+run,tree.replace(' rw,',' ro,',1)+run,
               tree.replace('overlay overlay','ext4 /dev/dm-0')+run,tree+run.replace('tmpfs tmpfs','ext4 /dev/dm-0'),
               tree+run.replace('rw,nosuid','ro,nosuid'),tree+run.replace('/run ','/run-tmp '),
               tree.replace('marble-trial9','foreign')+run,tree.replace('memory/upper','source/upper')+run,
               tree.replace('memory/work','memory/work2')+run,tree.replace('upperdir','other')+run,
               tree.replace('marble-trial9','marble-trial9:/')+run,tree.replace('upperdir=', 'lowerdir=/,upperdir=')+run,
               tree.replace('lowerdir=', 'datadir+=/,lowerdir=')+run,ok+'bad row\n']
        for damaged in tests:
            if mount(damaged,target)==0:raise ValueError(damaged)
            failures+=1
    return dict(input_shapes=samples,refused=failures,physical_boot=False,source='synthetic')
if __name__=='__main__':print(json.dumps(validate(),indent=2,sort_keys=True))
