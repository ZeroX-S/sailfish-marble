"""Single ALS client on the public system SensorFW bus. No HAL access."""
import base64,hashlib,sys
from pathlib import Path
here=Path(__file__).resolve().parent
def render(probe,mode):
    if mode not in ('before','after'):raise ValueError('mode')
    data=probe.read_bytes()
    if hashlib.sha256(data).hexdigest()!='6e62fd6aa2874cc7661dbb74c7f1845fa7ecdefacf41b75978c2590dd0478db8':raise ValueError('probe')
    check=('2bdef16d2bc82ea169c67aa99aa2e298227f114f711496146faae6309194179c' if mode=='before'
           else '5b3fd6d49b9af0f2723776df47f3ecf3c6eee280d82190aebe01d784471bdf96')
    s=(here.parent/'release-readiness/als/binder/session.sh').read_text().split('# Single-client baseline')[0]
    s=s.replace('[ "$p" = 7872 ]','echo "'+check+'  /proc/$p/root/usr/lib64/sensord-qt5/libalssensor-qt5.so" |sha256sum -c -')
    line=next(l for l in s.splitlines() if 'sha256sum' in l and '$PROBE' in l)
    s=s.replace(line,'').replace('install -m 755 "$PROBE"', 'PROBE=$w/sample\nbase64 -d >"$PROBE" <<\'PROBE_EOF\'\n'+base64.encodebytes(data).decode()+'PROBE_EOF\n'+line+'\ninstall -m 755 "$PROBE"')
    return s+'run_client normal\nrun_client standby\n'
if __name__=='__main__':
    print(render(Path(sys.argv[1]),sys.argv[2]))
