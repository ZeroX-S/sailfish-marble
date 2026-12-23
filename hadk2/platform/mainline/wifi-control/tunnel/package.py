"""Create the two-file opt-in test package from the already tested ARM64 plugin."""
from patched import candidate
from plugin import build,here,sys,os,Path,fcntl,need,sha,re
def recipe():
    original=(here.parents[1]/'supervision/pack.sh').read_text()
    return original.replace('supervision.spec','vpn.spec').replace('adaptation-marble-service-watch-0.1-1','adaptation-marble-connman-vpn-1.40+git44-1').replace('watch.rpm','route.rpm')
def assemble(d,slot,binding):
    need(re.fullmatch('pack[0-9]+',slot) and d.name=='tunnel-20261220' and not d.stat().st_mode&0o077,'destination')
    raw=candidate(d,'build2')
    need(sha(raw)=='8fca32d49cb47fc558ab0681e671357360a98937c17391945540fa8ecab77671','plugin assignment')
    success=(d/'fixed7/run.log').read_text()
    need('plugin=marble_vpn|source=tmpfs|sha='+sha(raw) in success and 'ipv6=2 packets transmitted, 2 packets received' in success and
         'cleanup=0|mode=stack' in success and 'phone_probe_exit=0|' in success,'initial radio isolation')
    need(sha(Path(build.__file__).read_bytes())=='0bd54366aa8d73c24ac0370e67fd4739ba67f343392ff4f7c5e26f2ccdff0545','runner')
    with Path(build.__file__).open('rb') as lock:
        fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        mf=d.parent/'sensor-events-20261219/build16/inputs.sha256'
        need(sha(mf.read_bytes())=='b36ae39f37ff17132304ff304b532e6f3987fddace839df2ddf52f108600a4c0','packager')
        parts={}
        for row in mf.read_text().splitlines():
            pin,k=row.split('  ')
            if k.startswith('tools/'):
                p=d.parent/'usb-supply-20261219'/k
                need(sha(p.read_bytes())==pin,k)
                parts[k]=p
        build.names=['route.rpm']
        ext,inner=build.scripts()
        inner=inner.replace('size=448m','size=48m')
        out=d/slot;out.mkdir()
        for k,data in [('marble_vpn.so',raw),('vpn.spec',(here/'vpn.spec').read_bytes()),('95-marble-vpn.conf',(here/'95-marble-vpn.conf').read_bytes())]:
            p=out/k;p.write_bytes(data);parts['source/'+k]=p
        p=out/'input.sh';p.write_text(recipe())
        build.submit(build.transport(binding),out,parts,ext,inner,p)
if __name__=='__main__':
    os.umask(0o077)
    assemble(Path(sys.argv[1]).resolve(),sys.argv[2],Path(sys.argv[3]))
