"""Create a trial-only post-storage extension for the guarded RAM candidate."""
from sources import *
from trial import account_scripts
from storage import START,derived,edit
OLD_INIT='daa11a7efef37904a095da1843e0e82358bc84c782b070df1f3fb7483a01d42a'
def launch(d):
    previous=source(d)
    body=checked(previous/'storage/storage-init',OLD_INIT)
    oldparts,meta=derived(previous)
    need(body==oldparts['storage-init'] and meta['updated']==OLD_INIT,'previous storage')
    inputs=read(d)
    before=inputs['user_creation']
    check='/usr/libexec/marble-official/assert-lv /home home\n'
    verified=account_scripts(inputs)[1].decode()
    selected=verified.split('exit 56; }\n')[1]
    need(selected==before.replace(check,'').replace('--groups users,privileged --create-home','--groups users,privileged,mtp --create-home'),'user script drift')
    revised=edit(before,'--groups users,privileged --create-home','--groups users,privileged,mtp --create-home')
    helper=(HERE/'media-alias.sh').read_text()
    revised+="""
# A missing removable-storage alias is not a reason to lose the display.
# The original UDisks2 late job is left for its own queue.
if ! (
set --
"""+helper+""");then
    echo 'marble_media_alias=unavailable' >&2
fi
"""
    need(revised.count(check)==1 and revised.count('useradd ')==1,'ownership')
    # Only replace the final command after the independently verified original
    # storage gate has completed. Do not change the package's underlying bytes.
    at=body.index(b'    put '+START[1:].encode()+b' 755 ')
    src=body[at:].split(b'\n',1)[1].split(b'\nMARBLE_TEXT_',1)[0]+b'\n'
    need(sha(src)==meta['after'][START]['sha256'],'patched start')
    new=edit(src,before.encode(),revised.encode())
    need(src!=new and new.count(check.encode())==1,'safe launch')
    subprocess.run(['sh','-n'],input=new,timeout=4,check=True)
    return src,new
def profile(d):
    previous=source(d)
    init=checked(previous/'storage/storage-init',OLD_INIT)
    src,updated=launch(d)
    old=(previous/'storage/publish').read_bytes()
    need(init.count(old)==1,'original publisher')
    new=edit(old,src,updated)
    new=edit(new,sha(src).encode()+b'  '+START[1:].encode()+b'\n',sha(updated).encode()+b'  '+START[1:].encode()+b'\n')
    label=START[1:].encode()+b' 0:0:755:1:'
    new=edit(new,label+str(len(src)).encode()+b'\n',label+str(len(updated)).encode()+b'\n')
    init=edit(init,old,new)
    # Operate on the mounted target path only. Neither the host's /etc nor
    # its kernel hostname is used as a source for the initial candidate.
    host=(HERE/'initial.sh').read_bytes().split(b'\n',1)[1]
    early=b'marble_initial_name() (\n'+host.replace(b'/etc',b'/sysroot/etc')+b')\n'
    early+=b'marble_initial_name || rescue trial-hostname\n'
    point=b'marble_publish_trial || rescue trial-compat\n'
    init=edit(init,point,point+early)
    account=updated.split(b'/usr/libexec/marble-official/assert-lv /home home\n',1)[1].split(b'if systemctl is-active --quiet start-user-session.service',1)[0]
    skip=b'/usr/libexec/marble-official/assert-lv /home home\n'
    need(updated.count(skip)==1 and updated.count(account)==1 and b'usermod' not in account and b'--groups users,privileged,mtp ' in account,'account')
    stock=account_scripts(read(d))[0]
    test=stock.split(b'if ! getent passwd defaultuser',1)[0]+account
    need(updated.count(test.split(b'exit 56; }\n')[1].split(skip)[0].split(b'if ! getent')[0])==1,'account segment')
    result={'init':init,'publish':new,'early':early,'start-hwc2-session.sh':updated,'user-extract.sh':test}
    for k,b in result.items():subprocess.run(['sh','-n'],input=b,timeout=4,check=True)
    need(init.count(updated)==1 and init.count(sha(updated).encode())==1 and init.count(sha(src).encode())==0,'linked pin')
    return result,dict(old_init=OLD_INIT,old_start=sha(src),new_start=sha(updated),start_bytes=len(updated),
            sha256={k:sha(v) for k,v in result.items()},role='trial-root-only',production_files_changed=False,
            created_user_mtp=True,existing_user_membership_changed=False,normal_boot_modified=False)

def save(d):
    os.umask(0o077)
    blobs,meta=profile(d)
    dest=d/'candidate'
    dest.mkdir()
    for k,b in blobs.items():(dest/k).write_bytes(b)
    (dest/'recipe.json').write_text(json.dumps(meta,sort_keys=True,indent=2)+'\n')
    return meta

if __name__=='__main__':
    d=Path(sys.argv[2]).absolute()
    if sys.argv[1]=='--emit':report=save(d)
    else:
        need(sys.argv[1]=='--check','--emit or --check DIR')
        blobs,report=profile(d)
        for k,b in blobs.items():need(checked(d/'candidate'/k,sha(b))==b,k)
        need(json.loads((d/'candidate/recipe.json').read_bytes())==report,'metadata')
    print(json.dumps(report,sort_keys=True,indent=2))
