#!/usr/bin/env python3
"""Replace only the test verifier in a copy of lab8. Reject any other FS."""
from pathlib import Path
import os,sys,shutil,subprocess,hashlib
here=Path(__file__).resolve().parent
def digest(p):
    with p.open('rb') as stream:return hashlib.file_digest(stream,'sha256').hexdigest()
def tool(name):
    return shutil.which(name) or '/opt/homebrew/opt/e2fsprogs/sbin/'+name
def main(d):
    os.umask(0o077)
    base=d.parent/'boot-candidate-20261219/revision2/lab8-qemu.ext4'
    dest=d/'lab8-mapped.ext4'
    assert not dest.exists() and not dest.is_symlink() and base.is_file() and not base.is_symlink()
    assert digest(base)=='f3bfcd2333303fbee6bf307d7f7bf67440d3105fe3ccc9834bf57c535dc590c3'
    def query(image,s):
        return subprocess.check_output([tool('debugfs'),'-R',s,image])
    before=query(base,'cat /marble-lab/test')
    assert hashlib.sha256(before).hexdigest()=='b8eafad616998424fb877ad1869e7d575b50b741b2ad30a73c83aafd84baaf4a'
    after=(here.parent/'transport/boot-assert.sh').read_bytes()
    assert before.split(b'[ "$(cat /sys/block/dm-0/dm/name)"')[0] in after
    assert before.split(b'= sailfish-root ]\n',1)[1] in after
    assert b'mounted_root=' in after and len(before)<len(after)<4096
    assert query(base,'blocks /marble-lab/test').split()==[b'60164']
    with base.open('rb') as src,dest.open('xb') as dst:shutil.copyfileobj(src,dst,2**20)
    with dest.open('r+b') as f:
        f.seek(60164*4096)
        assert f.read(4096)==before.ljust(4096,b'\0')
        f.seek(60164*4096); f.write(after)
    env=dict(os.environ,E2FSPROGS_FAKE_TIME='1797610000')
    subprocess.run([tool('debugfs'),'-w','-R','set_inode_field /marble-lab/test size '+str(len(after)),dest],env=env,check=True)
    assert query(dest,'cat /marble-lab/test')==after
    subprocess.run([tool('e2fsck'),'-fn',dest],check=True)
    print('fixture_sha='+digest(dest))
if __name__=='__main__':
    if not __debug__:sys.exit('assertions required')
    main(Path(sys.argv[1]).resolve())
