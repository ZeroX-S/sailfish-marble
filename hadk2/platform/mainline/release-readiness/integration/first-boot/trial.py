"""Replay the immutable v9 recipe with a temporary job exercise.
This never alters the logged input1 or installation run of the earlier study.
"""
from sources import *
import io,tarfile,fcntl,time,shlex
from receive import recipe,tool,Pace
from merge import extra
from cleanup import clear
from storage import edit
from material import *
from sources import HERE as here
def first(d):
    root=source(d)
    temp=d/'input1'
    if not temp.exists():temp=root/'input2'
    s=(temp/'run.log').read_text()
    tag,=re.findall(r'^input=(mbl-clean9[.]\w{8})$',s,re.M)
    need(s.startswith('boot='+LIVE+'|container=1445') and tag!=build.archive_id(root),'private boot')
    return tag
def confirm(d):
    cache=d/'input1'
    text=(cache/'run.log').read_text()
    need(text.endswith('result=0|cache=1\nphone_exit=0\n') and 'files=795|input_sha=f20d462c1d605d58b87806fc96ed2d499905d3d032573afeba35994f0ecfa3fa' in text,'inputs missing')
    need((cache/'invoke.sh').read_text()==recipe(source(d))[2],'input provenance')
    return first(d)

def account_scripts(inputs):
    block=inputs['user_creation']
    check='/usr/libexec/marble-official/assert-lv /home home\n'
    need(block.count(check)==1,'separate block guard')
    # Capabilities for block protection and the real boot are deliberately
    # unavailable. Exercise only the original user creation part.
    part=block.replace(check,'')
    stock='#!/bin/sh\nset -eu\nfail(){ echo "account_check=$1"; exit 56; }\n'+part
    fix=stock.replace('--groups users,privileged --create-home','--groups users,privileged,mtp --create-home')
    need(stock!=fix,'creation patch')
    return stock.encode(),fix.encode()

def generate(d):
    old=source(d)
    clean=read(d)
    # Rebuild the exact restricted environment and its preflight. Keep all
    # RPM scripts and triggers enabled and only replace the final test scope.
    _,all_input=build.generated(old,'combined')
    items,_,_,_=build.catalog(old)
    for k in ('before.sha256','after.sha256','links','regular','defaults.sha256','validate.sh','prepare-files.sh',
              'bootargs','cmdline','guard'):
        items[k]=all_input[k]
    for k,v in all_input.items():
        if k.startswith('settings/'):items[k]=v
    cache=first(d)
    seed=build.archive_id(old)
    body=all_input['isolate.sh'].decode().replace(seed,cache)
    need(seed not in body and 'DROP_CAPS' not in body and 'cap_sys_time' in body and '--no-new-privs' in body,'isolation')
    items['isolate.sh']=body.encode()
    mount=checked(ASSEMBLY/'combined.sh','e5d4cb51742496eb847b545e4b91ad3233e59ccd3d29837d4727fc9ce9d94ef2')
    mount=edit(mount,b'. "$base/android.sh"\n. "$base/layers.sh"\n',b'. "$base/run-jobs.sh"\n')
    mount=edit(mount,b'. "$base/roundtrip.sh"\n',b'')
    items['combined.sh']=mount
    guard='limited(){'+body.split('limited(){',1)[1].split('\n}',1)[0]+'\n}\n'
    items['inside.sh']=(guard+(here/'inside.sh').read_text()).encode()
    items['run-jobs.sh']=(here/'run-jobs.sh').read_bytes()
    from paths import script
    items['tests/transition.sh']=script().encode()
    items['tests/required.sha256']=build.text_lines(v['sha256']+'  '+k[1:] for k,v in sorted(clean['safeguards'].items()))
    items['tests/jobs']=build.text_lines(['0/'+k for k in sorted(clean['initial']+['late/'+LATE])])
    from first_profile import profile
    blobs,report=profile(d)
    need(json.loads((d/'candidate.json').read_bytes())==report,'trial material')
    for name,raw in blobs.items():need((d/'candidate'/name).read_bytes()==raw,name)
    items['tests/stock-user.sh']=account_scripts(clean)[0]
    items['tests/fixed-user.sh']=blobs['user-extract.sh']
    items['publish']=blobs['publish']
    items['storage-init']=blobs['init']
    items['early']=blobs['early']
    items['publish-test.sh']=(here/'publish-test.sh').read_bytes()
    items['tests/updated.sha256']=(report['new_start']+'  usr/libexec/marble-startup/start-hwc2-session.sh\n').encode()
    items['tests/changed.sha256']=build.text_lines(v['sha256']+'  '+k[1:] for k,v in sorted(clean['safeguards'].items()) if not k.endswith('/start-hwc2-session.sh'))
    items['tests/changed.sha256']+=items['tests/updated.sha256']
    for file in ('test-jobs.sh','media-alias.sh','initial.sh','negative.sh','queue-state.sh'):
        items['tests/'+file]=(here/file).read_bytes()
    items['SHA256SUMS']=build.sha_lines(items)
    template=(ASSEMBLY/'admit.sh').read_text()+(ASSEMBLY/'run.sh').read_text()
    cmd=template.replace('CACHE_ID',cache).replace('INPUT_HASH',sha(recipe(old)[1]['inputs.sha256'])).replace('TEST_MODE','combined').replace('MANIFEST_PIN',sha(items['SHA256SUMS']))
    for s in [cmd.encode()]+[v for k,v in items.items() if k.endswith('.sh')]:
        subprocess.run(['sh','-n'],input=s,check=True,timeout=4)
    return cmd,items

def submit(d,n,binding):
    need(re.fullmatch('case[0-9]+',n),'case')
    confirm(d)
    script,items=generate(d)
    m=tool()
    dest=d/n;dest.mkdir()
    (dest/'invoke.sh').write_text(script)
    for k,b in items.items():
        if not (k.endswith('.sh') or k=='SHA256SUMS' or k.startswith('tests/')):continue
        path=dest/k;path.parent.mkdir(exist_ok=True);path.write_bytes(b)
    with Path(m.__file__).open('rb') as lock:
        fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        cmd=m.transport(binding)+[shlex.join(['sh','-c',script])]
        with (dest/'run.log').open('xb') as output,subprocess.Popen(cmd,stdin=subprocess.PIPE,stdout=output,stderr=subprocess.STDOUT,bufsize=0) as proc:
            sink=Pace(proc.stdin.fileno())
            try:
                with tarfile.open(mode='w|',fileobj=sink,bufsize=65536,format=tarfile.USTAR_FORMAT) as t:
                    for k,b in sorted(items.items()):
                        need(not k.startswith('/') and '..' not in k and re.fullmatch('[a-zA-Z0-9/._+@-]+',k),k)
                        e=tarfile.TarInfo(k);e.mode=0o600;e.size=len(b);t.addfile(e,io.BytesIO(b))
                proc.stdin.close()
                rec=dict(bytes=sink.total,sha256=sink.token.hexdigest(),elapsed=round(time.monotonic()-sink.start,2),rate=1048576)
                (dest/'transfer.json').write_text(json.dumps(rec,sort_keys=True)+'\n')
                print(rec,flush=True)
                rc=proc.wait(timeout=617)
            except BrokenPipeError:rc=proc.wait(timeout=21) or 89
            except BaseException:
                if proc.poll() is None:proc.kill()
                raise
            output.write(f'phone_exit={rc}\n'.encode())
    return rc
def cleanup(d):
    old=source(d)
    code=clear(old)
    need(code.count(build.archive_id(old))==2,'retire control')
    return code.replace(build.archive_id(old),confirm(d))
if __name__=='__main__':
    os.umask(0o077)
    d=Path(sys.argv[2]).absolute()
    if sys.argv[1]=='--check':
        text,data=generate(d)
        print(sha(text.encode()),sha(data['SHA256SUMS']),len(data),sum(map(len,data.values())))
        print(data['tests/jobs'].decode())
    elif sys.argv[1]=='--cleanup':print(cleanup(d),end='')
    else:
        need(sys.argv[1]=='--run' and len(sys.argv)==5,'--run DIR caseN binding')
        sys.exit(submit(d,sys.argv[3],Path(sys.argv[4])))
