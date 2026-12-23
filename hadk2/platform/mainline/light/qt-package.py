"""Rebuild two adaptation RPMs to pin the fixed Qt backend and verify loader ABI."""
from display import *
from abi import inspect
def validate(d):
    old=(d/'qt-stock.so').read_bytes()
    new=(d/'qt1/libqtsensors_sensorfw.so').read_bytes()
    need(sha(old)=='a92285f13e3614a05ca5b3c341653d878528a0b344ff13bcf89546749a828820' and sha(new)=='d9c3e8dcb7d1f349f2c22d2f20492fbf0004a068f32085afb563b4fcadbf30ee','pin')
    x,a,l,_=inspect(old)
    y,b,m,n=inspect(new)
    need(x==y and set(x)=={'qt_plugin_instance','qt_plugin_query_metadata'} and n,'plugin exports')
    need(m==l+['ld-linux-aarch64.so.1'],'guard')
    need(b-a=={'_ZNK14QSensorReading9timestampEv','__stack_chk_guard','__stack_chk_fail','memcpy'} and a-b=={'_ZdlPvm'},'imports')
    print('plugin=two-exports|additional_dependency=stack-guard|export_delta=0')
    return new
def package(d,slot,binding):
    need(d.name=='brightness-20261219' and re.fullmatch('backend[0-9]+',slot) and os.getuid()!=0,'scope')
    with (src/'build.py').open('rb') as lock:
        fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        obj=validate(d)
        orig=d.parent/'sensor-events-20261219'
        parts=build.pack_inputs(orig)
        out=d/slot;out.mkdir()
        build.names=['backend.rpm','channel.rpm','channels.rpm']
        ext,inner=build.scripts()
        inner=inner.replace('size=448m','size=48m')
        spec=parts['source/light-policy.spec'].read_text()
        name='qt5-qtsensors-plugin-sensorfw = 5.6.3+git4-1.6.6.jolla'
        need(spec.count(name)==2,'version')
        spec=spec.replace(name,name+'.marble1')
        spec=rep(spec,'a92285f13e3614a05ca5b3c341653d878528a0b344ff13bcf89546749a828820',sha(obj))
        spec=rep(spec,'The Qt plugin remains\navailable for explicit process-level testing only. No service restart,\ndefault Qt override, sensor reader or test module is included.', 'The matching Qt backend is\ninstalled separately. Preserve the existing private copy for control tests.\nNo service is restarted.')
        aux=here.parent/'idle'
        inv=rep((aux/'board-sensors.spec').read_text(),'Release: 1','Release: 2')
        inv=rep(inv,'0.15.3-3','0.15.3-4')
        for key,data in [('qt-backend.spec',(here/'qt-backend.spec').read_bytes()),('default.so',obj),
                       ('light-policy.spec',spec.encode()),('board-sensors.spec',inv.encode()),
                       ('93-marble-light-hw-settings.ini',(aux/'93-marble-light-hw-settings.ini').read_bytes()),
                       ('60-marble-sensors.conf',(aux/'60-marble-sensors.conf').read_bytes())]:
            (out/key).write_bytes(data)
            parts['source/'+key]=out/key
        build.submit(build.transport(binding),out,parts,ext,inner,here/'pack-qt.sh')
if __name__=='__main__':
    os.umask(0o077)
    package(Path(sys.argv[1]).resolve(),sys.argv[2],Path(sys.argv[3]))
