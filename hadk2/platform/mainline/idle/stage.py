"""Generate one explicitly selected shell transaction. Default to trial only."""
from derive import *
import base64
def render_transaction(d,action='trial'):
    require(action in ('trial','stage','undo'),'unknown mode')
    b=(d/'pack1/events.rpm').read_bytes()
    require(digest(b)=='a86b2e02159ce1397298702acec4ef6a82e2c6bdcc26d73c2111b444a416daca','package')
    for path,content in [('./usr/libexec/marble-idle/ims-ipv6-events',render(d).encode()),
        ('./usr/lib/systemd/system/marble-ims-ipv6-policy.service.d/80-marble-events.conf',(here/'80-marble-events.conf').read_bytes())]:
        require(subprocess.check_output(['bsdtar','-xOf','-',path],input=b,timeout=4)==content,'unexpected file')
    s=(here/'preflight.sh').read_text()+(here/'stage.sh').read_text().replace('STAGE_SELECTION',action).replace('BASE64_RPM',base64.encodebytes(b).decode().rstrip())
    require('systemctl restart' not in s and 'systemctl stop' not in s and s.count('systemctl daemon-reload')==1 and 'systemctl daemon-reload' in s.split('rpm -e --noscripts --notriggers "$pkg"')[-1], 'only re-read units after undo')
    subprocess.run(['sh','-n'],input=s.encode(),check=True,timeout=3)
    return s
if __name__=='__main__':print(render_transaction(Path(sys.argv[1]).resolve(),sys.argv[2] if len(sys.argv)>2 else 'trial'),end='')
