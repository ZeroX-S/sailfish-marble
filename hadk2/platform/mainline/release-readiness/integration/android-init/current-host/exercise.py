"""Private candidate transaction. Mirrors only the pinned init files."""
from make import *
import shlex
def payload(d,tag):
    need(re.fullmatch('lab[0-9]+',tag),'tag')
    key='build1' if int(tag[3:])%2 else 'build2'
    files={'candidate.rpm':artifact(d,key),'current.rpm':previous(d),'lab.sh':(here/'lab.sh').read_bytes(),
           'old-board':pinned(d.parent/'board-packages-20261219/android.conf',PROFILE[502][0]),'old-base':proof(d)[502]}
    need(sha(files['candidate.rpm'])=='36776c6c1cd093c4513cd21190df9e7842e9b59cb285371222912aedb3253d85','candidate pin')
    files['inputs.sha256']=hashes(files)
    cmd=(here/'invoke.sh').read_text().replace('MANIFEST_SHA',sha(files['inputs.sha256'])).replace('RUNID',tag)
    if int(tag[3:])>=7:
        # Second observed snapshot includes the staged USB modes package.
        old="82c6963b1c28a7005d49d6c9f2d8d0d73127ce161eee934176c6b9e3661dd44c"
        new="7ae032cfc030a6cd71474f48ffbab1fe3be294fedd81f1686d990fc661a10064"
        before=sha(files.pop("inputs.sha256"))
        cmd=edit(cmd,old,new)
        lab=edit(files['lab.sh'].decode(),old,new)
        lab=edit(lab,"headers=802","headers=803",2)
        lab=edit(lab,"other_headers=801","other_headers=802")
        files['lab.sh']=edit(lab,'" = 802 ','" = 803 ',2).encode()
        files['inputs.sha256']=hashes(files)
        cmd=edit(cmd,before,sha(files['inputs.sha256']),2)
    for check in (cmd.encode(),files['lab.sh']):subprocess.run(['sh','-n'],input=check,timeout=4,check=True)
    return files,cmd
def run(d,tag):
    need(d.name=='boot-policy-20261220' and d.stat().st_mode&0o077==0,'workspace')
    with Path(build.__file__).open('rb') as guard:
        fcntl.flock(guard,fcntl.LOCK_EX|fcntl.LOCK_NB)
        files,cmd=payload(d,tag)
        out=d/tag;out.mkdir()
        (out/'invoke.sh').write_text(cmd)
        parts={}
        for name,blob in files.items():
            p=out/name;p.write_bytes(blob);parts[name]=p
        result=build.send_paced(bindings(d)+[shlex.join(['sh','-c',cmd])],parts,out)
        record=result.stdout.decode()+result.stderr.decode(errors='replace')+'exit='+str(result.returncode)+'\n'
        (out/'run.log').write_text(record)
        print(record)
        need(result.returncode==0 and 'kgsl_lab=ended|rc=0|active_unchanged=1|leftovers=0|audio=11' in record,'session')
if __name__=='__main__':
    os.umask(0o077)
    if len(sys.argv)!=4 or sys.argv[2]!='--isolated':raise SystemExit('DIR --isolated labN')
    run(Path(sys.argv[1]).resolve(),sys.argv[3])
