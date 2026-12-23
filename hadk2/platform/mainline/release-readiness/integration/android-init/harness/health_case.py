#!/usr/bin/env python3
"""LXC test root for unprivileged hardware manager and Health. No Android init."""
from pathlib import Path
import subprocess,re
here=Path(__file__).resolve().parent
EXE='d9c65881df3bea99df3f52c2ef1c0159c85c6f43d829d24b65425000eae88856'
def add_client(d,parts):
    from exercise import change,checked
    parts['dispatch']=checked(d/'build1/dispatch',EXE)
    parts['health.sh']=(here/'health.sh').read_bytes()
    g=parts['guest.sh'].decode()
    g=g[:g.index('[ ! -e /init ]')]+'''[ ! -e /init ] && [ ! -e /dev/input ] && [ ! -e /dev/block ] && [ ! -e /dev/snd ] ||exit 38
[ -d /dev/socket ] && [ ! -e /dev/socket/property_service ] && [ ! -e /home ] ||exit 39
echo "bounds=private|caps=0|nnp=1|network=lo|guest_sdk=32|android_init=not-started"
'''+g[g.index('for ns in mnt'):]
    g=g.replace('commands_executed=0','donor_init_commands=0')
    g=change(g,"echo 'probe=finished'","""echo '"""+EXE+"""  /bin/dispatch' |sha256sum -c -
. /health.sh
echo 'probe=finished'""")
    parts['guest.sh']=g.encode()
    s=parts['runtime.sh'].decode()
    fragment=(here/'imports.inc').read_text()
    s=change(s,'cat "$pkg/scope.conf" >>"$config"',fragment+'\ncat "$pkg/scope.conf" >>"$config"')
    s=change(s,'"$config")" = 42 ]','"$config")" = 63 ]')
    s=change(s,'timeout -k 2 13 lxc-start','timeout -k 2 25 lxc-start')
    s=s.replace('android_commands=0','donor_init_commands=0')
    s=change(s,'mount --bind "$stage" /run/marble-halium','''for name in binder hwbinder vndbinder;do
 [ -c "/dev/$name" ] && [ -c "/proc/1445/root/dev/$name" ] ||exit 69
 [ "$(stat -Lc %d:%i:%t:%T "/dev/$name")" = "$(stat -Lc %d:%i:%t:%T "/proc/1445/root/dev/$name")" ] ||exit 71
done
mount --bind "$stage" /run/marble-halium''')
    s=change(s,"echo 'lxc_after=STOPPED",'''grep -Fxq 'health_endpoint=verified|production_init=0|ipa_started=0|boot_started=0' "$copy/evidence/status" ||exit 67
grep -Fxq 'guest_health_exit=0' "$copy/evidence/status" ||exit 68
for n in binder hwbinder vndbinder;do
 stat -Lc "public_after=$n|id=%t:%T|mount=%d|ino=%i" "$input/dev/$n"
done
echo 'lxc_after=STOPPED''')
    parts['runtime.sh']=s.encode()
    parts['exercise.sh']=parts['exercise.sh'].replace(b'timeout -k 2 24 unshare',b'timeout -k 2 35 unshare')
    parts['exercise.sh']=parts['exercise.sh'].replace(b'|binder_opened=0|',b'|real_binder_opened=0|')
    for name in ('guest.sh','runtime.sh','exercise.sh','health.sh'):
        subprocess.run(['sh','-n'],input=parts[name],check=True)
