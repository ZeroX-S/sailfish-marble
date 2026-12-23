"""Collect only a newly installed private root and its package-content delta."""
from pathlib import Path
import shlex,tarfile,io,fcntl,time
import re,sys,os,json,stat,subprocess,hashlib,gzip,base64
from cache_inputs import scope,source,label,here,use,receive,edit,checked,need,BATCH
from set10 import assemble,sha,material
import full10,set10
PIN='5294642a4cc5672add10911eb42bd26c0967b7748577cab3327a95d76adeb28b'
INVENTORY='417fcdfc73a50aca43fd4a259e002c068b03d22386e47af59fdc37c37b794f06'
RAW='ec40cc317ae8da4985c76595f642932d1e025b9491a68d7979de0900c317d4ea'
def records(d):
    rows=json.loads(checked(d/'release10/inventory.json',INVENTORY))['assembly']
    need(len(rows)==795 and len({v['sha256'] for v in rows})==795,'release identities')
    return rows
def content(d):
    known=set()
    for row in records(d):
        tags=assemble.read_package(d.parent,row)
        for path,mode,link,h,flags in assemble.rpm_files(tags):
            if stat.S_ISREG(mode) and not flags&64 and re.fullmatch('[0-9a-f]{64}',h):known.add(h)
    need(19500<len(known)<20500,'unexpected RPM inputs')
    return (''.join(v+'\n' for v in sorted(known))).encode()
def build_inputs(d,preview=False):
    work=scope(d)
    orig=set10.cache(d)
    fresh=label(d,not preview)
    cmd,items=full10.generation(d)
    need((d/'case2/invoke.sh').read_text()==cmd,'installation recipe')
    prior=sha(items.pop('SHA256SUMS'))
    tree=work/'tool2'
    need(checked(tree/'scan.c',RAW)==(here/'scan.c').read_bytes(),'snapshot source')
    report=checked(tree/'build.log','b81cce5937982627d7a45d5040429da07b26905841ae7619e8df48961e69d18b').decode()
    need('refuse_unrelated_root=1' in report and 'private_build_cleaned=yes|rc=0' in report,'build')
    items['snapshot']=checked(tree/'snapshot',PIN)
    items['known']=content(d)
    items['isolate.sh']=edit(items['isolate.sh'],orig.encode(),fresh.encode())
    split=b'cooldown profile\n'
    body=edit((here/'capture.inc').read_text(),'SCANNER_PIN',PIN).encode()
    body=edit(body,b'    mkdir "$tool/selected"',(here/'initial-state.inc').read_bytes()+b'    mkdir "$tool/selected"')
    items['combined.sh']=edit(items['combined.sh'],split,split+body)
    need(b'--installed-private-root' in items['combined.sh'] and
        items['combined.sh'].index(b'--installed-private-root') < items['combined.sh'].index(b'. "$base/android.sh"'),'order')
    for text in (items['combined.sh'],items['isolate.sh']):subprocess.run(['sh','-n'],input=text,check=True)
    items['SHA256SUMS']=assemble.sha_lines(items)
    cmd=edit(edit(cmd,orig,fresh),prior,sha(items['SHA256SUMS']))
    need('timeout -k 5 560' in cmd and ' /run/mbl-estage.' in cmd,'bounds')
    subprocess.run(['sh','-n'],input=cmd.encode(),check=True)
    return cmd,items
def checksum(f):
    h=hashlib.sha256()
    with f.open('rb') as fp:
        for b in iter(lambda:fp.read(262144),b''):h.update(b)
    return h.hexdigest()
def extract(folder):
    log=folder/'run.log'
    need(not log.is_symlink() and log.stat().st_size<180000000,'run length')
    lines=[];reading=False;done=False;total=0
    packed=folder/'changes.gz'
    with log.open('rb') as inp,packed.open('xb') as out:
        for line in inp:
            if line.startswith(b'capture_begin='):
                need(not reading and not done,'duplicate start')
                reading=True
                tag=line.split(b'=',1)[1]
                lines.append(line)
            elif line.startswith(b'capture_end='):
                need(reading and line==b'capture_end='+tag,'mismatched frame')
                reading=False;done=True
                lines.append(line)
            elif reading:
                need(len(line)<160 and line.endswith(b'\n'),'line length')
                chunk=base64.b64decode(line[:-1],validate=True)
                out.write(chunk)
            else:lines.append(line)
    need(not reading and done,'no valid capture')
    report=b''.join(lines)
    need(report.endswith(b'phone_exit=0\n') and b'snapshot_cleanup=1|retained_target=unchanged\n' in report,'cleanup')
    need(f'compressed={packed.stat().st_size}|hash={checksum(packed)}\n'.encode() in report,'packed stream')
    with gzip.open(packed,'rb') as stream:
        h=hashlib.sha256()
        for b in iter(lambda:stream.read(262144),b''):
            total+=len(b);need(total<125000000,'expanded size')
            h.update(b)
    need(f'capture_bytes={total}|hash={h.hexdigest()}\n'.encode() in report,'unpacked stream')
    (folder/'filtered.log').write_bytes(report)
    return total
def transmit(t,folder,binding,setup):
    command,items=setup
    need(folder.parent==t and folder.resolve()==folder and not folder.exists(),'fresh destination')
    m=receive.tool()
    with Path(m.__file__).open('rb') as lock:
        fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        folder.mkdir()
        for k in ('SHA256SUMS','isolate.sh','combined.sh','known','installed.tsv','after.sha256'):
            (folder/k).write_bytes(items[k])
        (folder/'invoke.sh').write_text(command)
        args=m.transport(binding)+[shlex.join(['sh','-c',command])]
        with (folder/'run.log').open('xb') as logs,subprocess.Popen(args,stdin=subprocess.PIPE,stdout=logs,
                  stderr=subprocess.STDOUT,bufsize=0) as proc:
            sink=receive.Pace(proc.stdin.fileno())
            try:
                with tarfile.open(fileobj=sink,mode='w|',bufsize=65536,format=tarfile.USTAR_FORMAT) as arc:
                    for k,v in sorted(items.items()):
                        need(re.fullmatch(r'[A-Za-z0-9_.@+/-]+',k) and not k.startswith('/') and '..' not in k,'paths')
                        entry=tarfile.TarInfo(k);entry.size=len(v);entry.mode=0o600
                        arc.addfile(entry,io.BytesIO(v))
                proc.stdin.close()
                seconds=time.monotonic()-sink.start
                info=dict(bytes=sink.total,limit=receive.RATE,elapsed=round(seconds,2),digest=sink.token.hexdigest())
                (folder/'control.json').write_text(json.dumps(info,sort_keys=True)+'\n')
                print(info,flush=True)
                rc=proc.wait(timeout=620)
            except BrokenPipeError:rc=proc.wait(timeout=28) or 97
            except BaseException:
                if proc.poll() is None:proc.kill()
                raise
            logs.write(('phone_exit='+str(rc)+'\n').encode())
            return rc
def main():
    os.umask(0o077)
    d=Path(sys.argv[1]).resolve()
    t=scope(d)
    if len(sys.argv)==2:
        cmd,items=build_inputs(d,True)
        print(sha(cmd.encode()),sha(items['SHA256SUMS']),len(items['known'].splitlines()),len(items));return 0
    need(sys.argv[2]=='--run' and len(sys.argv)==5 and re.fullmatch('case[0-9]+',sys.argv[3]),'arguments')
    folder=t/sys.argv[3]
    setup=build_inputs(d)
    rc=transmit(t,folder,Path(sys.argv[4]),setup)
    if rc==0:
        print('fresh_export_bytes',extract(folder))
    else:
        # Show only terminal state and typed probe errors, never file bodies.
        with (folder/'run.log').open('rb') as fp:
            for line in fp:
                if re.match(rb'^(snapshot_error|capture_bytes|profile_export|clean|phone_exit|budget|state=installed|guard_error)',line):
                    print(line[:155].decode(errors='replace').rstrip())
    return rc
if __name__=='__main__':sys.exit(main())
