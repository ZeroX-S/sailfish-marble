#!/usr/bin/env python3
"""Run the actual system calculator only in a disposable application root."""
import base64,gzip
from private import *
EXE='882a7d687165f2a03965e47832fd995c31ffb2ee4649c56d2fe16ea5429bd6ec'
FOCUS_EXE='9ff2d4756ca8e834b92420d9660175122f68e625075edeada1f8ab154d82a247'
def assemble(d,jobs,folder=None,focus=False):
    check(jobs in ('0','2','2 3','0 1','0 1 2 3'),'modes')
    files={'calc-server':d/'calc-build2/calc-server','app.sh':here/'app.sh','private-view.sh':here/'private-view.sh'}
    if focus:files['calc-server']=d/'calc-build3/calc-server'
    if folder:
        for k in ['app.sh','private-view.sh']:files[k]=folder/k
    check(digest(files['calc-server'])==(FOCUS_EXE if focus else EXE),'executable')
    for k in ['app.sh','private-view.sh']:
        subprocess.run(['sh','-n',files[k]],timeout=3,check=True)
    s,items=recipe(d,'private-v3',files)
    s=replace(s,'chmod 755 client app.sh calc-server private-view.sh','chmod 755 client calc-server\n mkdir -m 700 samples')
    a=s.index(' cat > "$w/run-view"')
    b=s.index('\n}\ndb(){',a)
    s=s[:a]+' echo "program=jolla-calculator|private=1"'+s[b:]
    s=replace(s,'for job in v3egl v3opaque v3alpha;','for job in '+jobs+';')
    s=replace(s,'unshare -m --net --ipc --propagation private sh "$w/run-view"','unshare -m --net --ipc --pid --fork --kill-child --propagation private sh "$w/private-view.sh"')
    s=replace(s,'  cat "$job.err"',r'''  if [ -s "$job.err" ];then
   head -c 3000 "$job.err"
   echo
  fi
  if [ -d "$w/calc-root" ];then rmdir "$w/calc-root" ||return 62;fi''')
    s=replace(s,' || [ -s "$job.err" ]','')
    s+=r'''
for sample in "$w"/samples/*.pgm;do
 [ -f "$sample" ] && [ ! -L "$sample" ] ||exit 73
 case "$sample" in "$w"/samples/[0123]-[01234].pgm) ;;*)exit 74;;esac
 echo "frame_begin=${sample##*/}"
 gzip -1 -c "$sample" |base64
 echo "frame_end=${sample##*/}"
 sha256sum "$sample" |awk '{print "digest="$1}'
 sleep .1
done
'''
    if focus:
        check(jobs in ('0','0 1'),'focus test')
        s=replace(s,'[0123]-[01234].pgm)', '[01]-[01234].pgm|"$w"/samples/[01]-c[01234].pgm)')
    check('run-view' not in s and 'sh "$w/launch"' not in s and '/run/display/wayland-0' not in files['private-view.sh'].read_text(),'socket isolation')
    subprocess.run(['sh','-n'],input=s,text=True,check=True,timeout=3)
    return s,items
def trial(d,out,binding,jobs,focus=False):
    cmd,items=assemble(d,jobs,focus=focus)
    out.mkdir()
    for k in ('app.sh','private-view.sh'):(out/k).write_bytes(items[k].read_bytes())
    (out/'suite.sh').write_text(cmd)
    (out/'SHA256SUMS').write_bytes(manifest(items))
    items['SHA256SUMS']=out/'SHA256SUMS'
    ssh=build.transport(binding)+[shlex.join(['/usr/libexec/marble-official/busybox','timeout','-k','4','105','taskset','-c','0','nice','-n','19','sh','-c',cmd])]
    result=build.send_paced(ssh,items,out)
    text=result.stdout.decode(errors='replace')
    def capture(match):
        name,raw,h=match[1],match[2],match[3]
        compressed=base64.b64decode(''.join(raw.split()),validate=True)
        check(len(compressed)<3500000,name)
        data=gzip.decompress(compressed)
        size,prefix=(332895,b'P5\n456 730\n255\n') if '-c' in name else (2592017,b'P5\n1080 2400\n255\n')
        check(len(data)==size and data.startswith(prefix) and hashlib.sha256(data).hexdigest()==h,'PGM')
        with (out/(name+'.gz')).open('xb') as f:f.write(compressed)
        return f'isolated_frame={name}|sha256={h}\n'
    text=re.sub(r'^frame_begin=([0-3]-c?[0-4]\.pgm)\n([a-zA-Z0-9+/=\n]+?)^frame_end=\1\ndigest=([0-9a-f]{64})\n',capture,text,flags=re.M)
    check('frame_begin=' not in text,'partial frame')
    text+=result.stderr.decode(errors='replace')+f'phone_probe_exit={result.returncode}|case=calculator\n'
    (out/'suite.log').write_text(text)
    print('\n'.join(l for l in text.splitlines() if not re.match(r'^\d+\.\d+ ',l))[-5200:])
    return result.returncode
if __name__=='__main__':
    os.umask(0o077)
    check(len(sys.argv)==6 and re.fullmatch('calc[0-9]+',sys.argv[3]),'--test DIR calcN binding modes')
    d=Path(sys.argv[2]).resolve()
    check(os.getuid()!=0 and d.name=='graphics-client-20261219','output')
    if sys.argv[1] in ('--show','--show-focus'):
        print(assemble(d,sys.argv[5],focus=sys.argv[1]=='--show-focus')[0])
    else:
        check(sys.argv[1] in ('--test','--focus'),'mode')
        with Path(build.__file__).open('rb') as lock:
            fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
            sys.exit(trial(d,d/sys.argv[3],Path(sys.argv[4]),sys.argv[5],focus=sys.argv[1]=='--focus'))
