#!/usr/bin/env python3
"""Send only the pinned trial archive, via file descriptor. Never restart anything."""
from pathlib import Path
import hashlib,os,subprocess,shlex,runpy,json,sys,re
here=Path(__file__).resolve().parent
recipe=runpy.run_path(str(here/'build-trial.py'))
def need(ok,reason):
    if not ok:raise ValueError(reason)
if __name__=='__main__':
    os.umask(0o077)
    need(len(sys.argv)==5 and sys.argv[1]=='--temporary-rpm' and re.fullmatch(r'run[0-9]+\.log',sys.argv[4]),'usage')
    d=Path(sys.argv[2]).resolve()/'integration'
    s=json.loads(Path(sys.argv[3]).read_text())
    need(s['peer']=='192.168.3.103' and s['boot_id']=='717ffe79-92d6-44ea-80ed-e52a7fd3abc7','stale handset')
    ssh=['ssh','-T','-i',s['key'],'-o','IdentitiesOnly=yes','-o','BatchMode=yes','-o','StrictHostKeyChecking=yes',
         '-o','UserKnownHostsFile='+s['known_hosts'],'-o','ConnectTimeout=6','-o','ServerAliveInterval=5','-o','ServerAliveCountMax=2','root@'+s['peer']]
    code=recipe['compose']()
    need((d/'run.sh').read_text()==code,'recipe mismatch')
    before="""set -eu
umask 077
export LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin
[ "$(cat /proc/sys/kernel/random/boot_id)" = 717ffe79-92d6-44ea-80ed-e52a7fd3abc7 ]
tr '\\000' '\\n' </proc/device-tree/compatible |grep -Fxq xiaomi,marble
grep -Fxq ID=sailfishos /etc/sailfish-release
grep -Fxq VERSION_ID=5.3.0.26 /etc/sailfish-release
[ "$(id -u):$(uname -r)" = 0:7.2.8 ]
[ "$(findmnt -rn -o FSTYPE --target /run)" = tmpfs ]
[ "$(df -Pk /run|awk 'END{print $4}')" -gt 2700000 ]
[ "$(awk '/^MemAvailable:/{print $2}' /proc/meminfo)" -gt 4500000 ]
[ "$(cat /sys/class/power_supply/qcom-battmgr-bat/temp)" -lt 370 ]
tmp=$(mktemp -d /run/marble-pair.XXXXXXXX)
trap 'rm -rf -- "$tmp"' EXIT
export PROBE=$tmp/mobile.tar
bb=/usr/libexec/marble-official/busybox
"$bb" timeout -k 3 105 cat > "$PROBE"
cat > "$tmp/transaction" <<'TEST'
"""
    end="""TEST
rc=0
"$bb" timeout -k 12 110 taskset -c 0 nice -n 17 sh "$tmp/transaction" || rc=$?
rm -rf -- "$tmp"
trap - EXIT
[ ! -e "$tmp" ]
echo "transfer_cleaned=yes|rc=$rc"
exit "$rc"
"""
    script=before+code+end
    subprocess.run(['sh','-n'],input=script,text=True,check=True)
    p=d/'mobile.tar'
    with p.open('rb') as src,(d/sys.argv[4]).open('x') as log:
        need(hashlib.file_digest(src,'sha256').hexdigest()==recipe['bundle'],'input bytes')
        src.seek(0)
        result=subprocess.run(ssh+[shlex.join(['sh','-c',script])],stdin=src,stderr=subprocess.STDOUT,stdout=log,timeout=245)
        print('phone_exit='+str(result.returncode),file=log,flush=True)
    sys.exit(result.returncode)
