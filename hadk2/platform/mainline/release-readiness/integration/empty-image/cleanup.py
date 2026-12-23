"""Remove only this boot's exact staged RPM cache and collect read-only state."""
from assemble import *
def clear(d):
    cache=archive_id(d)
    _,pins,_=recipe(d)
    need(sha(pins['inputs.sha256'])=='f20d462c1d605d58b87806fc96ed2d499905d3d032573afeba35994f0ecfa3fa','stage identity')
    body=(here/'clear.sh').read_text().replace('CACHE_ID',cache).replace('INPUT_HASH',sha(pins['inputs.sha256']))
    body+=(here/'requirements.sh').read_text()
    body+=(here.parent/'trial/post.sh').read_text()
    body+=(here.parents[2]/'parity/probe-preserved-audio11.sh').read_text()
    body+="""
if grep -Eq '/run/(mbl-clean9|mbl-image9)[.]' /proc/self/mountinfo;then exit 76;fi
[ "$(lxc-info -n android -pH)" = 1445 ]
[ -f /run/marble-halium/mounted ] && [ ! -e /run/marble-halium/hardware-policy ] && [ ! -e /marble-trial9 ]
echo 'production_root=unchanged|temporary_mounts=0|candidate_installed=0'
"""
    subprocess.run(['sh','-n'],input=body,text=True,check=True)
    return body
if __name__=='__main__':print(clear(Path(sys.argv[1]).absolute()),end='')
