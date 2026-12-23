#!/usr/bin/env python3
"""Reproducible short build of the DSME observer against pinned sources."""
from trial import *
import difflib,json
THERMAL=here.parents[2]/'thermal'
SRC='marble-thermal.c'
PATCH='0001-dsme-revisit-delayed-zones.patch'
BASE='53c5eac1002b7eb78b4ef72072c7b1eb8c9ea8a5f895ded6a65a0731435c8225'
def sub(s,a,b):
    need(s.count(a)==1,a)
    return s.replace(a,b)
def transform():
    s=verified(THERMAL/SRC,'2b62a5276c7fc3cbeabff70781e389e694020f80bd9d315515b184e5363bbaee').decode()
    old=s
    s=sub(s,'#include "dbusproxy.h"', '''#include "dbusproxy.h"
#include "heartbeat.h"
#include <time.h>''')
    s=sub(s,'static unsigned retries;','''static unsigned retries;
/* Set only while connected and waiting for a missing input. The fast
 * startup timer is bounded. After it expires, piggyback on a heartbeat
 * from DSME instead of scheduling a periodic wakeup. */
static bool waiting;
static time_t next_check;''')
    s=sub(s,'''    if (missing && retries++ < 30)
        discover_id=dsme_create_timer(2000,discover,NULL);''','''    waiting = missing;
    if (missing && retries < 30) {
        ++retries;
        discover_id=dsme_create_timer(2000,discover,NULL);
    }''')
    s=sub(s,'    retries=0;','''    retries=0;
    waiting=false;
    next_check=0;''')
    s=sub(s,'    if (!discover_id) discover_id=dsme_create_timer(1,discover,NULL);','''    if (!discover_id) {
        waiting=true;
        discover_id=dsme_create_timer(1,discover,NULL);
    }''')
    s=sub(s,'DSME_HANDLER(DSM_MSGTYPE_DBUS_DISCONNECT, from, msg)', '''DSME_HANDLER(DSM_MSGTYPE_HEARTBEAT, from, msg)
{
    struct timespec now;
    (void)msg;
    if (!waiting || discover_id || !endpoint_is_dsme(from))
        return;
    /* Bound the extra work even if the kicker is being resynchronized.
     * A new discovery is asynchronous and never blocks a heartbeat reply. */
    if (clock_gettime(CLOCK_MONOTONIC,&now) != 0 || now.tv_sec < next_check)
        return;
    next_check=now.tv_sec+10;
    discover_id=dsme_create_timer(1,discover,NULL);
}
DSME_HANDLER(DSM_MSGTYPE_DBUS_DISCONNECT, from, msg)''')
    s=sub(s,'    DSME_HANDLER_BINDING(DSM_MSGTYPE_DBUS_CONNECTED),','''    DSME_HANDLER_BINDING(DSM_MSGTYPE_HEARTBEAT),
    DSME_HANDLER_BINDING(DSM_MSGTYPE_DBUS_CONNECTED),''')
    patch=''.join(difflib.unified_diff(old.splitlines(True),s.splitlines(True),'a/thermal/'+SRC,'b/thermal/'+SRC))
    return s.encode(),patch
def sources(d):
    new,patch=transform()
    need((here/PATCH).read_text()==patch,'patch')
    files={SRC:new,'marble-temps.h':verified(THERMAL/'marble-temps.h','bc8e7916575ffd727a0e36d1f13be678a96ff9935dcc8ff8fa09041e8d149b66')}
    ref=d.parent/'adaptation-rc1-20261218/ref'
    tar=verified(ref/'dsme.tar.gz','67b015814af6c288edbb33c146d29982197a1584973fe11d7ed5ebbddc9d9768')
    with tarfile.open(fileobj=io.BytesIO(tar),mode='r:gz') as archive:
        for name in ('include/dsme/modules.h','include/dsme/timers.h','modules/heartbeat.h',
                     'modules/thermalmanager.h','modules/dbusproxy.h'):
            path='dsme-0.84.9/'+name
            payload=archive.extractfile(path).read()
            need((ref/path).read_bytes()==payload,name)
            files[name]=payload
    return files
def tools(d):
    parent=d.parent/'usb-supply-20261219'
    entries=json.loads(verified(parent/'tool-inputs.json','58c3cb78fac30c989677c469ef7d3c173f141665042777feca19e550adc854bb'))
    bundle={}
    for name in ['binutils','cpp','gcc','glibc-devel','glibc-headers','gmp','libgomp','libxcrypt-devel','linux-glibc-devel','mpc','mpfr','libdsme-devel']:
        v=entries[name]
        p=parent/'tools'/v['file']
        need(not p.is_symlink() and p.stat().st_size==v['size'] and build.digest(p)==v['sha256'],name)
        bundle['tools/'+p.name]=p
    return bundle
def scripts():
    need(build.digest(Path(build.__file__))=='0bd54366aa8d73c24ac0370e67fd4739ba67f343392ff4f7c5e26f2ccdff0545','paced build')
    build.names=['observer.so']
    ext,inner=build.scripts()
    inner=sub(inner,'size=448m','size=288m')
    inner=sub(inner,' rm "$r/in.cpio"',' rm "$r/in.cpio"\n sleep .5')
    return ext,inner
if __name__=='__main__':
    os.umask(0o077)
    d=Path(sys.argv[2]).resolve()
    need(d.name=='power-session-20261219' and os.getuid()!=0,'workspace')
    if sys.argv[1]=='--diff':
        print(transform()[1],end='')
    elif sys.argv[1]=='--check':
        print(json.dumps({k:sha(v) for k,v in sources(d).items()},indent=2,sort_keys=True))
    else:
        need(sys.argv[1]=='--build' and len(sys.argv)==5 and re.fullmatch(r'build\d+',sys.argv[3]),'--build dir buildN binding')
        with Path(build.__file__).open('rb') as lock:
            fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
            dest=d/sys.argv[3];dest.mkdir()
            parts=tools(d)
            for k,payload in sources(d).items():
                p=dest/k;p.parent.mkdir(exist_ok=True,parents=True);p.write_bytes(payload)
                parts['source/'+k]=p
            ext,inner=scripts()
            build.submit(build.transport(Path(sys.argv[4])),dest,parts,ext,inner,here/'compile.sh')
