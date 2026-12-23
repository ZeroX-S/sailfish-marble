from display import *
import abi
def main(d,slot,binding):
    need(d.name=='brightness-20261219' and re.fullmatch(r'pack[0-9]+',slot) and os.getuid()!=0,'scope')
    a=abi.compare(d)
    need(a['same_exports'] and a['same_libs'] and a['bind_now'] and a['added']==['memcmp','strcpy'] and not a['removed'],'module')
    for slot_id,v,power in [(1,1,4),(2,0,4),(3,1,4),(4,1,4),(7,1,0)]:
        s=(d/f'delay{slot_id}.log').read_text()
        need(s.count(f'ack=1|old_power={power}|entry={v}|before_ack={v}|new_power=0')==2 and
             'module_count=25|display_match=1|state_driver=1' in s and 'cleanup=0' in s and 'phone_probe_exit=0' in s,slot_id)
    need(digest(src/'build.py')=='0bd54366aa8d73c24ac0370e67fd4739ba67f343392ff4f7c5e26f2ccdff0545','packager')
    with (src/'build.py').open('rb') as lock:
        fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        out=d/slot;out.mkdir()
        build.names=['display.rpm']
        ext,inner=build.scripts()
        inner=inner.replace('size=448m','size=48m')
        mf=d.parent/'sensor-events-20261219/build16/inputs.sha256'
        need(digest(mf)=='b36ae39f37ff17132304ff304b532e6f3987fddace839df2ddf52f108600a4c0','tools')
        parts={}
        for row in mf.read_text().splitlines():
            h,k=row.split('  ')
            if not k.startswith('tools/'):continue
            path=d.parent/'usb-supply-20261219'/k
            need(digest(path)==h,k)
            parts[k]=path
        for p in [d/'display1/display.so',here/'98-marble-display.conf',here/'marble-display.spec']:
            (out/p.name).write_bytes(p.read_bytes())
            parts['source/'+p.name]=out/p.name
        build.submit(build.transport(binding),out,parts,ext,inner,here/'pack-display.sh')
if __name__=='__main__':
    os.umask(0o077)
    main(Path(sys.argv[1]).resolve(),sys.argv[2],Path(sys.argv[3]))
