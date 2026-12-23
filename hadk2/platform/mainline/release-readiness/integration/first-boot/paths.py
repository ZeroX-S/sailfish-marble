"""Generate the same reviewed UDisks2 compatibility transaction for a trial
and one narrowly identified phone. The default is a read-only plan."""
from sources import *
import re
def script():
    body=(HERE/'transition.sh').read_text()
    need(body.count('MEDIA_PROGRAM')==1,'repair template')
    part=(HERE/'media-alias.sh').read_text()
    need('ln -sT' in part and 'rm ' not in part,'alias semantics')
    body=body.replace('MEDIA_PROGRAM','set --\n'+part)
    subprocess.run(['sh','-n'],input=body.encode(),check=True,timeout=3)
    return body
def envelope(action):
    need(action in ('inspect','repair','restore'),'scope')
    first=(ASSEMBLY/'admit.sh').read_text()
    # Cache-consuming operations have finished before any production change.
    code=first+'''[ "$(findmnt -nr -o FSTYPE --target /)" = ext4 ]
[ "$(findmnt -nr -o SOURCE --mountpoint /)" = /dev/mapper/sailfish-root ]
[ "$(rpm -q udisks2)" = udisks2-2.10.2+git1-1.12.5.jolla.aarch64 ]
[ "$(rpm -q oneshot)" = oneshot-0.6.12-1.6.3.jolla.noarch ]
[ "$(rpm -q --qf '%{SHA1HEADER}' udisks2)" = d2827505665ed2421253b98b5e0ed70b3bd9cef7 ]
[ "$(rpm -q --qf '%{SHA1HEADER}' oneshot)" = 7cbdd44e03fdc475a33b29773bed168800bc0d6e ]
[ "$(stat -c %u:%g:%a /run/media)" = 0:0:755 ]
[ "$(stat -c %u:%g:%a /media)" = 0:0:755 ]
[ ! -L /run/media ] && [ ! -L /media ]
[ "$(findmnt -nro TARGET --target /media)" = / ]
[ "$(findmnt -nro TARGET --target /run/media)" = /run ]
[ "$(findmnt -nro TARGET --target /etc/oneshot.d/0/late)" = / ]
[ "$(find /etc/oneshot.d/0/late -mindepth 1 -maxdepth 1 ! -name udisks2-symlink-mount-path|wc -l)" = 0 ]
[ "$(cat /sys/class/backlight/ae94000.dsi.0/bl_power)" = 4 ]
"$bb" timeout -k 1 3 loginctl list-sessions --no-legend --no-pager |awk '$4=="seat0"{n++;if($2==100000&&$3=="defaultuser")seen++}END{exit !(seen==1&&n==1)}'
[ "$("$bb" timeout -k 1 3 loginctl list-sessions | grep seat0 | tr -s " " |cut -d' ' -f4)" = defaultuser ]
echo "verified=uid100000|session=seat0|target=unmounted|related_packages=2"
echo "body=BODY_PIN|action=MODE"
"$bb" timeout -k 2 15 taskset -c 0 nice -n 19 /bin/sh -s -- --MODE <<'MARBLE_MEDIA_JOB'
BODY
MARBLE_MEDIA_JOB
[ "$(live_state)" = "$before" ]
echo "production_processes=stable|rpm_headers=unchanged|boot=unchanged"
'''
    code=code.replace('BODY_PIN',sha(script().encode())).replace('MODE',action).replace('\nBODY\n','\n'+script()+'\n')
    if action!='inspect':
        code=code.replace('echo "body=',"""for n in /run/mbl-clean9.* /run/mbl-image9.*;do [ ! -e "$n" ] && [ ! -L "$n" ] ||exit 15;done
echo "body=""")
    subprocess.run(['sh','-n'],input=code.encode(),check=True,timeout=3)
    return code
if __name__=='__main__':
    if len(sys.argv)>2:raise SystemExit('inspect, repair or restore')
    print(envelope(sys.argv[1] if len(sys.argv)>1 else 'inspect'),end='')
