"""Prepare five Marble service entries. Never execute a hardware launcher here."""
from pathlib import Path
import os,re,subprocess,hashlib,sys,textwrap
here=Path(__file__).resolve().parent
prefix='/usr/libexec/marble-supervise'
runner='b79429a6f8f1995756e1b7afec615bf6770d4a61af7252b0cfebc040b497d647'
unitmap={'modem':'marble-halium-modem','camera':'marble-halium-camera','vibrator':'marble-halium-vibrator','ims':'marble-official-ims','gnss':'marble-official-gnss'}
official='/usr/libexec/marble-official/'
inputs={
 'modem':('start',official+'marble-halium-modem/modem-start','d1b63e012bc19001593adcbea2384ed14cc126c3a62bfbe315f083d44ef000ff'),
 'camera':('cam-start',official+'marble-halium-camera/start','9c4c2b6d4bb4c6e0a4fd5b64574473ebbc80f69386cc99e7c832fa53f0293a4d'),
 'camera-body':('cam','/usr/share/marble-halium/camera/phone-android-camera3.sh','a586abe6a9311b89c2e49a4528c2c6d9fba8bf2057c102f072febd63291197e4'),
 'vibrator':('vib-start',official+'marble-halium-vibrator/start','3efda7d6a16bbb6c101fbbabb826794983e824f19b8a1eac0a74683bcadbd261'),
 'vibrator-body':('vibrator','/usr/share/marble-halium/vibrator/phone-vibrator-probe.sh','d941ce45c24ab6fc8e8eec737e6effcb5662b86f08e9929e24f82bf34342d21d'),
 'ims':('ims',official+'ims/start-official-ims.sh','796c4d7adc01d9eef35e6b4e2c643ba4e60abef3bfb9f62d670494f917fe8e20'),
 'gnss':('gnss',official+'gnss/start-gnss.sh','9c377b73e4ee99b495c193b5c9bb931e341ef39fc26bcd342c8b0a070f4b8296')}
params={
 'modem':'--pid "$rmtfs_pid" --pid "$primary_pid" --pid "$secondary_pid" --pid "$netmgr_pid" --state "$modem/state" --socket "$stage/netmgr/socket/netmgr_connect_socket" --unit "$slot1" --unit "$slot2" --unit "$netmgr_unit" --unit "$oem_tftp_unit" ${netd_unit:+--unit "$netd_unit"}',
 'camera':'--unit "$provider_unit" --unit "$media_unit"',
 'vibrator':'--unit "$unit"',
 'ims':'--pid "$data_pid" --pid "$rtp_pid" --pid "$proxy_pid"',
 'gnss':'--pid "$gnss_pid" --pid "$location_pid"'}
waitpoint={
 'modem':'while :; do\n    kill -0 "$rmtfs_pid"',
 'camera':'                while systemctl is-active --quiet "$provider_unit" &&',
 'vibrator':'    while systemctl is-active --quiet "$unit"; do sleep 2; done',
 'ims':'while kill -0 "$data_pid" "$rtp_pid" "$proxy_pid" 2>/dev/null; do sleep 1; done',
 'gnss':'while kill -0 "$gnss_pid" && kill -0 "$location_pid"; do sleep 2; done'}
def need(ok,what):
    if not ok:raise ValueError(what)
def digest(data):return hashlib.sha256(data).hexdigest()
def checksh(s):subprocess.run(['sh','-n'],input=s,text=True,check=True,timeout=3)
def read(d,k):
    f,_,h=inputs[k]
    b=(d/'src'/f).read_bytes()
    need(digest(b)==h,k)
    return b.decode()
def extension(k):
    # If the watcher is missing, fails, or sees a transition, the original
    # loop immediately checks authoritative conditions. Only the original
    # traps own resource cleanup. A background wait keeps TERM interruptible.
    return f'''# Begin Marble passive supervision
if [ -x {prefix}/watcher ]; then
    {prefix}/watcher --parent "$$" {params[k]} </dev/null &
    marble_monitor_pid=$!
    wait "$marble_monitor_pid" || :
    unset marble_monitor_pid
fi
# End Marble passive supervision
'''
def adapt(d,k):
    text=read(d,k)
    if k in ('camera','vibrator'):
        old='exec /bin/sh ./'+Path(inputs[k+'-body'][1]).name
        need(text.count(old)==1 and 'sha256sum' in text.split(old)[0],k)
        # Keep checking the full original runtime tree. Only use the extended
        # script for the service mode following successful verification.
        return text.replace(old,'exec /bin/sh '+prefix+'/'+k+'-body')
    name=k.removesuffix('-body')
    anchor=waitpoint[name]
    need(text.count(anchor)==1 and 'systemd-notify' in text.split(anchor)[0],k)
    insert=textwrap.indent(extension(name),anchor[:len(anchor)-len(anchor.lstrip())])
    new=text.replace(anchor,insert+anchor)
    need(new.replace(insert,'')==text and new.count('systemd-notify')==text.count('systemd-notify'),k)
    return new
def filename(k):
    return {'modem':'modem-start','ims':'start-official-ims.sh','gnss':'start-gnss.sh'}.get(k,k)
def build(d):
    files={'watcher':(d/'build1/watcher').read_bytes()}
    need(digest(files['watcher'])==runner,'binary')
    for k in inputs:
        script=adapt(d,k)
        checksh(script)
        files[filename(k)]=script.encode()
    start='''#!/bin/sh
set -eu
[ "$#" = 1 ] ||exit 20
case "$1" in
'''
    for k,unit in unitmap.items():
        base=inputs[k][1]
        seen=[k,k+'-body'] if k in ('camera','vibrator') else [k]
        lines=[inputs[n][2]+'  '+inputs[n][1] for n in seen]
        lines.extend(digest(files[filename(n)])+'  '+prefix+'/'+filename(n) for n in seen+['watcher'])
        if k=='modem':
            lines+=['c0675304ac897f4dfcef12ad5a6c42d2d3455b6a00ad39c053e245280403e8d6  /usr/libexec/marble-halium-modem/modem-radio.sh',
                    '4999dc1c239ddc90bd75c9998f045255e41e7a0f7dc24862c77d741ef070f10c  /usr/libexec/marble-halium-modem/modem-storage.sh']
        start+=f''' {k}) legacy={base};script={filename(k)};;
'''
        files[k+'.sha256']=('\n'.join(lines)+'\n').encode()
        files[unit+'.conf']=f'''[Service]
ExecStart=
ExecStart=/bin/sh {prefix}/run {k}
'''.encode()
    start+=''' *)exit 21;;
esac
root=/usr/libexec/marble-supervise
if [ "$(uname -r)" = 7.2.8 ] && [ -f /run/marble-hardware ] &&
   sha256sum -c "$root/$1.sha256" >/dev/null 2>&1;then
    case "$1" in
      camera|vibrator) exec /bin/sh "$root/$script";;
      *) exec "$root/$script";;
    esac
fi
echo "marble_supervision=fallback|role=$1|reason=provider-change" >&2
case "$1" in
 camera|vibrator) exec /bin/sh "$legacy";;
 *) exec "$legacy";;
esac
'''
    checksh(start)
    files['run']=start.encode()
    return files
if __name__=='__main__':
    os.umask(0o077)
    d=Path(sys.argv[1]).resolve()
    out=d/'generated';out.mkdir()
    for k,b in build(d).items():(out/k).write_bytes(b)
    print('scripts=7|overrides=5|no_hardware_executed=1')
