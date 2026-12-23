"""Replay or prepare a private RPM installation with two connected sessions."""
from rpm_trial import (BIN,NEVRA,recipe,raw,sha,sys,os,Path,HERE,split_inputs,
                       candidate,artifacts,need,single,bundle,re,save,subprocess)
from verify import exact
RPM='6b4ebac0bf31704375c8b9096b35ed4400caed3ca0364c80e56bba83efcf07d9'
PKG=NEVRA+'|301f347649a61ce4ff9b6be4756943528f027593'
def validate(folder,exe):
    f=folder/'manager.rpm'
    rpm=raw(f)
    need(sha(rpm)==RPM and raw(folder/'compile.sh').decode()==recipe(),'package binding')
    need(exe==raw(folder/'source/split-fixed')==subprocess.check_output(['bsdtar','-xOf',f,'.'+BIN],timeout=4),'manager bytes')
    need(raw(HERE/'helper.spec')==raw(folder/'source/helper.spec'),'spec')
    exact(raw(folder/'build.log').decode(),'package='+PKG,'file='+BIN+'|100755|'+sha(exe),RPM+'  manager.rpm',
          'scriptlets=0|triggers=0|network=isolated','private_build_cleaned=yes|rc=0','exit=0')
    return rpm
def create(d,slot,prefix,results=None):
    need(slot in ('pack1','pack2') and prefix in [64,73],'profile')
    if not results:results={**artifacts(d,'link2'),'dual-fixed':candidate(d,'gateway2')}
    _,_,files=split_inputs(d,'gateway2',prefix,2,results)
    files.pop('hashes')
    files['manager.rpm']=validate(d/slot,files.pop('connmand'))
    files['transaction']=raw(HERE/'transaction.sh')
    files['isolate']=single(files['isolate'].decode(),'install -m755 connmand "$r/run/connmand"',
        '''source="$PWD/private-db/root/usr/libexec/marble-net-test/connmand"
[ -f "$source" ] && [ ! -L "$source" ] && [ "$(stat -f -c %T "$source")" = tmpfs ]
install -m755 "$source" "$r/run/connmand"
cmp "$source" "$r/run/connmand"
echo 'exec_source=verified_private_rpm|same_bytes=1' ''').encode()
    archive,script,files=bundle(files)
    start=script.index('"$bb" timeout -k 3 65')
    end=script.index('[ "$init" = "$(baseline)" ]',start)
    script=script[:start]+'"${bb}" timeout -k 3 75 taskset -c 0 nice -n 19 unshare --mount --fork --kill-child --propagation private /bin/sh transaction "$mode" "$net"\n'+script[end:]
    subprocess.run(['sh','-n'],input=files['transaction'],timeout=4,check=True)
    return archive,script,files
if __name__=='__main__':
    os.umask(0o077)
    need(len(sys.argv)==5 and re.fullmatch('case[0-9]+',sys.argv[2]),'WORK caseN packN PREFIX')
    d=Path(sys.argv[1]).resolve()
    slot=sys.argv[3];prefix=int(sys.argv[4])
    save(d/sys.argv[2],dict(tag='gateway2',role='split-fixed',prefix=prefix,rounds=2,slot=slot),*create(d,slot,prefix))
