"""Embed only reviewed ordinary-user clients for phone.py's bounded run."""
import base64,hashlib,runpy,sys
from pathlib import Path
here=Path(__file__).resolve().parent
def render(work,mode):
    src=runpy.run_path(str(here/'light-read.py'))['render'](work.parent/'als-binder-20261219/client1/als-session','after')
    if mode=='qt':
        reader=work.parent/'sensor-events-20261219/build8/light-reader'
        if hashlib.sha256(reader.read_bytes()).hexdigest()!='bbd4c23cc700b95b0324ce07b2502655bf01ac30171d7fd79fa68c750f7baf68':raise ValueError('reader')
        return src.split('\nrun_client normal\n')[0]+"\nbase64 -d > \"$w/light-reader\" <<'BIN_EOF'\n"+base64.encodebytes(reader.read_bytes()).decode()+"BIN_EOF\n"+(here/'qt-light.sh').read_text()
    if mode!='proximity':raise ValueError('task')
    f=work/'prox1/proximity-session'
    want='3021018b3ee023f38ea53824d7ba461b420f4146460fe0e75364f8bbe0b827ca'
    if hashlib.sha256(f.read_bytes()).hexdigest()!=want:raise ValueError('subscriber')
    s,t=src.split("<<'PROBE_EOF'\n")
    t=t.split('\nPROBE_EOF\n')[1].replace('6e62fd6aa2874cc7661dbb74c7f1845fa7ecdefacf41b75978c2590dd0478db8',want)
    s=s.replace('/SensorManager/alssensor local.ALSSensor','/SensorManager/proximitysensor local.ProximitySensor')
    return s+"<<'PROBE_EOF'\n"+base64.encodebytes(f.read_bytes()).decode()+'PROBE_EOF\n'+t.replace('request lux','request proximity')
if __name__=='__main__':
    print(render(Path(sys.argv[1]).resolve(),sys.argv[2]))
