"""Build the data-only device profile after comparing the active and archived HAL."""
from package import package
from derive import here,require,boot
from pathlib import Path
import sys,os,re

def derive(d):
    active=(d/'sensors-live-20261219-182155.log').read_text()
    previous=(d.parent/'hadk-after11-20261218/hidl-list.log').read_text()
    rows=lambda text:re.findall(r'^sensor_info[|].*$',text,re.M)
    require(len(rows(active))==52 and rows(active)==rows(previous) and 'boot='+boot in active,'HAL list')
    types={int(x) for x in re.findall(r'^sensor_info\|type=(\d+)\|',active,re.M)}
    require({1,2,4,5,8,19}<=types and not types & {6,7,12,13,23},'unexpected hardware')
    live=(d/'light-qt-20261219-181709.log').read_text()
    require('boot='+boot in live and 'qt_lux=1|t=79151216915|level=0' in live and
            'qt_ambient=1|t=79155619825|level=1' in live and 'cleanup=0' in live,'missing production light samples')
    return {f:(here/f).read_bytes() for f in ['board-sensors.spec','60-marble-sensors.conf','93-marble-light-hw-settings.ini']}

if __name__=='__main__':
    os.umask(0o077)
    d=Path(sys.argv[1]).resolve()
    package(d,sys.argv[2],Path(sys.argv[3]),derive(d),'pack-sensors.sh','inventory.rpm')
