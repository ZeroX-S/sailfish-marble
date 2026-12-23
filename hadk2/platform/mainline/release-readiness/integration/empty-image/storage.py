"""Prepare volatile trial support for an already verified 795-RPM root.
All replacements are pinned. They exist only in the temporary overlay.
Neither the original packages nor the normal LVM path is rewritten.
"""
from assemble import *
from material import rpm,LAUNCH,ETC,SLOT,HOLD
from engine import NEW_INIT
LIBEXEC='/usr/libexec/'
OFF=LIBEXEC+'marble-official/'
ASSERT=OFF+'assert-lv'
MOUNTS=OFF+'trial-mounts.awk'
UI=OFF+'marble-halium-hwc2/'
RADIO=OFF+'marble-halium-physical-radio/'
MAIN=LIBEXEC+'marble-startup/'
PREFIX='/usr/share/marble-init-policy/'
GRAPHICS=MAIN+'prepare-graphics.sh'
PREP=UI+'prepare-sidecar-hwc2-lxc.sh'
START=MAIN+'start-hwc2-session.sh'
ROOT_GATES=[PREP,UI+'start-sidecar-hwc2-session.sh',LIBEXEC+'marble-kgsl-ready/prepare-sidecar-hwc2-lxc.sh',START]
BRANCHES=[UI+'start-sailfish-ui.sh',RADIO+'phone-core-wlan.sh',RADIO+'phone-core-typec.sh']
SELECTED=b'trial=9|storage=overlay|confirmation=held|profile=hardware_policy\n'
TOUCH={ASSERT,GRAPHICS,*ROOT_GATES,*BRANCHES,PREFIX+'board.sha256',PREFIX+'SHA256SUMS',LAUNCH+'launcher.sha256',LAUNCH+'prepare.sh'}
def raw_files(d):
    _,_,_,packages=catalog(d)
    result={}
    for n in ['halium-official-std','kgsl-ready','startup-readiness','init-policy']:
        r=packages['adaptation-marble-'+n]
        raw=checked(d.parent/r['relative'],r['sha256'])
        result.update(rpm(raw,TOUCH.__contains__))
        time.sleep(.085)
    need(set(result)==TOUCH and len(TOUCH)==13,'source coverage')
    for k,(mode,b) in result.items():
        need(b.endswith(b'\n') and b'\0' not in b and mode in (0o644,0o755),'script format '+k)
    return result

def edit(s,source,repl):
    need(s.count(source)==1,'wrong source: '+str(source[:52]))
    return s.replace(source,repl)
def edits(d):
    old=raw_files(d)
    new={k:b for k,(mode,b) in old.items()}
    new[MOUNTS]=(here/'trial-mounts.awk').read_bytes()
    check=(here/'storage.sh').read_bytes().split(b'\n',1)[1]
    check=edit(check,b'SELECTED_HASH',sha(SELECTED).encode())
    check=edit(check,b'MOUNTS_HASH',sha(new[MOUNTS]).encode())
    begin=b'#!/bin/sh\nset -eu\n'
    need(new[ASSERT].startswith(begin),'original root guard')
    # The legacy branch is retained verbatim. Only an explicit trial or a
    # root overlay selects the additional checks. Failure never falls through.
    branch=b'''export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
if [ -e /etc/marble-trial9 ] || [ -L /etc/marble-trial9 ] || [ "$(findmnt -nr -o FSTYPE --target /)" = overlay ];then
    marble_trial_layout "$@" || exit $?
    marble_trial_system || exit $?
    exit 0
fi
'''
    new[ASSERT]=edit(new[ASSERT],begin,begin+check+branch)
    # For direct FSTYPE tests the next statement in each script checks
    # assert-lv. Retain all later display / ABI / hardware prerequisites.
    test=b'[ "$(findmnt -nr -o FSTYPE --target /)" = ext4 ] && [ -f /run/marble-hardware ] ||'
    use=b'''case "$(findmnt -nr -o FSTYPE --target /)" in
    ext4|overlay) [ -f /run/marble-hardware ] ;;
    *) false ;;
esac ||'''
    for k in ROOT_GATES:
        new[k]=edit(new[k],test,use)
        need(b'fail sidecar-root-required\n/usr/libexec/marble-official/assert-lv / root' in new[k],k)
    for k in BRANCHES:
        new[k]=edit(new[k],b'\n    ext4)\n',b'\n    ext4|overlay)\n')
        need(b'/usr/libexec/marble-official/assert-lv / root' in new[k],k)
    # Preserve the launcher's nested checksums, all the way to the deployed
    # policy set. No change to the generated Android files is needed.
    def replace_pin(file,key):
        new[file]=edit(new[file],sha(old[key][1]).encode(),sha(new[key]).encode())
    replace_pin(GRAPHICS,PREP)
    replace_pin(PREFIX+'board.sha256',PREP)
    replace_pin(PREFIX+'board.sha256',GRAPHICS)
    replace_pin(PREFIX+'SHA256SUMS',PREFIX+'board.sha256')
    replace_pin(LAUNCH+'prepare.sh',PREFIX+'SHA256SUMS')
    replace_pin(LAUNCH+'launcher.sha256',LAUNCH+'prepare.sh')
    for k,b in new.items():
        need(k==MOUNTS or b!=old[k][1],k)
        need('audio' not in k and 'aw882' not in k and b'@@' not in b,'scope')
        if k.endswith('.sh') or k==ASSERT:
            subprocess.run(['sh','-n'],input=b,check=True,timeout=3)
    result={k:(old[k][0] if k in old else 0o644,b) for k,b in new.items()}
    return old,result,check

def meta(data):
    return {k:dict(sha256=sha(b),bytes=len(b),mode='%o'%mode) for k,(mode,b) in sorted(data.items())}
def publish(d):
    old,new,check=edits(d)
    def sums(values):
        return '\n'.join(sha(b)+'  '+k[1:] for k,(mode,b) in sorted(values.items()))
    def specs(values):
        return '\n'.join(k[1:]+' 0:0:%o:1:%d'%(mode,len(b)) for k,(mode,b) in sorted(values.items()))
    checks=[]
    for tag,data in [('old',old),('new',new)]:
        checks.append('''check_TAG() (
    while read -r name info;do
        [ -f "$name" ] && [ ! -L "$name" ] && [ "$(bb readlink -f "$name")" = "/sysroot/$name" ] ||exit 65
        [ "$(bb stat -c %u:%g:%a:%h:%s "$name")" = "$info" ] ||exit 66
    done <<'METADATA'
SPEC
METADATA
    bb sha256sum -s -c - <<'SUMS' ||exit 67
PIN
SUMS
)
'''.replace('TAG',tag).replace('SPEC',specs(data)).replace('PIN',sums(data)))
    lines=['''# The caller already verified the original files and mount protection.
marble_publish_trial() (
    umask 077
    cd /sysroot ||exit 61
    [ "$(bb pwd)" = /sysroot ] ||exit 62
    [ ! -e usr/libexec/marble-official/trial-mounts.awk ] && [ ! -L usr/libexec/marble-official/trial-mounts.awk ] ||exit 63
    bb awk -v target=/sysroot -f - /proc/self/mountinfo <<'LAYOUT' ||exit 64
'''+new[MOUNTS][1].decode()+'LAYOUT\n',*checks,
'''    check_old || exit $?
    put() {
        dest=$1
        work=$(bb mktemp "$dest.tx.XXXXXXXX") ||exit 68
        bb cat > "$work" ||exit 69
        bb chmod "$2" "$work" ||exit 70
        bb mv -f "$work" "$dest" ||exit 71
    }
''']
    for i,(k,(mode,b)) in enumerate(sorted(new.items())):
        end=f'MARBLE_TEXT_{i}'
        need(end.encode() not in b,'heredoc')
        lines.append(f"    put {k[1:]} {mode:o} <<'{end}' ||exit 72\n"+b.decode()+end+'\n')
    lines.append('''    check_new || exit $?
    (cd usr/libexec/marble-policy-launch && bb sha256sum -s -c launcher.sha256) ||exit 73
    (cd usr/share/marble-init-policy && bb sha256sum -s -c SHA256SUMS) ||exit 74
)
''')
    segment=''.join(lines).encode()
    subprocess.run(['sh','-n'],input=segment,timeout=4,check=True)
    return old,new,check,segment

def derived(d):
    old,new,check,script=publish(d)
    original=checked(directory(d)/'derived/init',NEW_INIT)
    anchor=b'trial_args && trial_files /sysroot || rescue trial-final\n'
    gate=b'''marble_publish_trial || rescue trial-compat
trial_volumes || rescue trial-layout-change
for lv in /dev/sda33 /dev/mapper/sailfish-root /dev/mapper/sailfish-home;do
    [ "$(bb blockdev --getro "$lv")" = 1 ] || rescue lost-trial-protection
done
(umask 077;bb cat /proc/sys/kernel/random/boot_id > /run/marble-trial/storage-boot) || rescue trial-proof
'''
    init=edit(original,anchor,anchor+script+gate)
    need(init.index(anchor)<init.index(b'marble_publish_trial ||')<init.index(b'bb touch /run/marble-hardware'),'order')
    need(init.replace(script+gate,b'')==original,'init scope')
    subprocess.run(['sh','-n'],input=init,timeout=3,check=True)
    return {'storage-init':init,'storage':check,'publish':script,'trial-mounts.awk':new[MOUNTS][1]},dict(
        previous=NEW_INIT,updated=sha(init),before=meta(old),after=meta(new),
        changed_paths=len(old),added_paths=[MOUNTS],release_rpms_changed=False,
        original_device_changes=False,trial_boot=False)
if __name__=='__main__':
    os.umask(0o077)
    d=Path(sys.argv[2]).absolute()
    blobs,report=derived(d)
    folder=d/'storage'
    if sys.argv[1]=='--prepare':folder.mkdir()
    else:need(sys.argv[1]=='--check','--prepare or --check DIR')
    for k,b in blobs.items():
        if sys.argv[1]=='--prepare':(folder/k).write_bytes(b)
        need(checked(folder/k,sha(b))==b,k)
    print(json.dumps(report,sort_keys=True,indent=2))
