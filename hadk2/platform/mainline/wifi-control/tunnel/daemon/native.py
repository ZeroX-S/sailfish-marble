"""Serial, paced, bounded build using only the private ARM64 RAM view."""
from material import HERE,PARENT,materials,raw,sha,need,Path,json,re,sys,os,subprocess
from plugin import build
from patched import single
import base64,fcntl,shlex,tarfile
PIN='180ed5e803280d5c2ce2b24a2286944965efa3d1f8dce8b82f26850a3f69f609'
def split(rec):
    keys=sorted(rec['inputs'])
    need(len(keys)==108,'translation units')
    return [keys[i:i+27] for i in range(0,len(keys),27)]
def make_sources(d):
    headers,sources,rec=materials(d)
    previous=d.parent/'tunnel-20261220'
    need(sha(raw(d/'inputs.json'))==PIN and json.loads(raw(d/'inputs.json'))==rec,'source inputs')
    need(sha(Path(build.__file__).read_bytes())=='0bd54366aa8d73c24ac0370e67fd4739ba67f343392ff4f7c5e26f2ccdff0545','transport')
    toolset=build.inputs(d.parent/'sensor-events-20261219',True)
    manifest=raw(previous/'build2/inputs.sha256')
    need(sha(manifest)=='b30ce5207cc190e8f18b469d1b34405877c8683110c04bbbabf19ed1c2c02fae','tool set')
    prior=dict((k,pin) for pin,k in (s.split('  ') for s in manifest.decode().splitlines()) if k in toolset)
    parts={k:toolset[k] for k in prior}
    need(len(parts)==13 and all(prior[k]==build.digest(f) for k,f in parts.items()),'C tools')
    parts.update({'tools/'+n:f for n,f in headers.items()})
    sources['config.h']=raw(HERE/'config.h')
    return parts,sources,rec
def invoke(d,dest,binding,parts,data,recipe,outputs):
    build.names=list(outputs)
    cmd,inner=build.scripts()
    cmd=single(cmd,'-lt 400000','-lt 2100000')
    cmd=cmd.replace('pidof sensorfwd','pidof connmand')
    cmd=single(cmd,'work=$(mktemp','''[ "$(pidof connmand)" = 5874 ] && [ "$(pidof lipstick)" = 14607 ]
[ "$(cat /sys/class/net/wlan0/carrier)" = 1 ]
[ "$(rpm -q adaptation-marble-native-aw88263s)" = adaptation-marble-native-aw88263s-0.1-11.aarch64 ]
work=$(mktemp''')
    inner=single(inner,'size=448m','size=320m')
    inner=single(inner,' rm "$r/in.cpio"',' rm "$r/in.cpio"\n sleep .25')
    dest.mkdir()
    for k,b in data.items():
        f=dest/'source'/k
        f.parent.mkdir(exist_ok=True,parents=True)
        with f.open('xb') as fp:fp.write(b)
        parts['source/'+k]=f
    for key,body in [('inside.sh',inner),('compile.sh',recipe)]:
        f=dest/key;f.write_text(body);parts[key]=f
    manifest=dest/'inputs.sha256'
    manifest.write_text(''.join(build.digest(f)+'  '+k+'\n' for k,f in sorted(parts.items())))
    parts['inputs.sha256']=manifest
    cmd=single(cmd,'MANIFEST_PIN',build.digest(manifest))
    (dest/'invoke.sh').write_text(cmd)
    for body in [cmd,inner,recipe]:
        subprocess.run(['sh','-n'],input=body,text=True,check=True,timeout=5)
    args=build.transport(binding)+[shlex.join(['sh','-c',cmd])]
    r=build.send_paced(args,parts,dest)
    results={}
    def decode(m):
        name=m[1]
        need(name in outputs and name not in results,'output')
        results[name]=base64.b64decode(''.join(m[2].split()),validate=True)
        return 'returned='+name+'\n'
    report=re.sub(r'^output_begin=([\w.-]+)\n([A-Za-z0-9+/=\n]+?)^output_end=\1\n',decode,r.stdout.decode(errors='replace'),flags=re.M)
    need('output_begin=' not in report,'incomplete result')
    report+=r.stderr.decode(errors='replace')+'exit='+str(r.returncode)+'\n'
    (dest/'build.log').write_text(report)
    print(report,flush=True)
    need(r.returncode==0 and 'private_build_cleaned=yes|rc=0' in report and set(results)==set(outputs),'build failed')
    need('production_pid=5874\n' in report and 'final_pid=5874\n' in report,'original service')
    for k,b in results.items():
        need(0<len(b)<2100000 and sha(b)+'  '+k in report.splitlines(),k)
        (dest/k).write_bytes(b)
def objname(key):
    return key[:-2].replace('/','_')+'.o'
def collect(d,tag,group,src):
    need(re.fullmatch('set[1-4][a-z]',tag) and int(tag[3])==group,'job')
    home=d/tag
    recipe=(home/'compile.sh').read_text()
    need(recipe==(HERE/'compile.sh').read_text(),'recipe drift')
    log=(home/'build.log').read_text()
    bundle=home/'objects.tgz'
    need(sha(raw(bundle))+'  objects.tgz' in log.splitlines() and 'private_build_cleaned=yes|rc=0' in log and
        log.endswith('exit=0\n') and 'group_done=27|' in log,'compilation')
    units=split(json.loads(raw(d/'inputs.json')))[group-1]
    need(re.findall(r'^compile=(.*)$',log,re.M)==units,'compiled files')
    manifest=(home/'inputs.sha256').read_text().splitlines()
    for k in units:
        need(sha(src[k])+'  source/'+k in manifest and raw(home/'source'/k)==src[k],k)
    blobs={}
    with tarfile.open(bundle,'r:gz') as arc:
        for entry in arc:
            if entry.isdir() and entry.name=='.':continue
            n=entry.name.removeprefix('./')
            need(entry.isfile() and n in {objname(k) for k in units} and n not in blobs and 0<entry.size<=800000,n)
            obj=arc.extractfile(entry).read()
            need(obj[:6]==b'\x7fELF\x02\x01' and obj[16:20]==b'\x01\0\xb7\0','ELF object')
            blobs[n]=obj
    need(len(blobs)==27,'missing object')
    return blobs
def run(d,tag,binding):
    need(re.fullmatch('set[1-4][a-z]',tag),'new group')
    group=int(tag[3])
    parts,data,rec=make_sources(d)
    units=split(rec)[group-1]
    source={k:v for k,v in data.items() if k.endswith('.h') or k in units}
    source['units']=('\n'.join(units)+'\n').encode()
    invoke(d,d/tag,binding,parts,source,(HERE/'compile.sh').read_text(),['objects.tgz'])
    collect(d,tag,group,data)
if __name__=='__main__':
    os.umask(0o077)
    need(len(sys.argv)==4,'WORK setN[a-z] BINDING')
    with Path(build.__file__).open('rb') as lock:
        fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        run(Path(sys.argv[1]).resolve(),sys.argv[2],Path(sys.argv[3]))
