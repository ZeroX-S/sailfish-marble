#!/usr/bin/env python3
"""Full 795-RPM transaction with scripts, triggers and guarded LXC view.
The real firmware mounts used by the installer remain read-only throughout.
"""
import json,sys,re,os,subprocess
from pathlib import Path
import set10
from set10 import need,checked,edit,assemble,receive,admit,original,material,OLD,NEW,V9,V10,ID,sha,use
from transaction import control
from volatile import overlay
here=Path(__file__).resolve().parent
H=here.parent/'harness'
QTI='vendor/lib64/hw/android.hardware.health@2.0-impl-2.1-qti.so'
QH='51581aff72a238e9daee47d03c98910c92b16ba5e10f7fbc18fcafe581a15175'
CH='fcdf8ddb49a5bee991c22f7040e887bf4812e820de724a3710d194d8c8a8e7d2'
PROFILE='90fa6cb0cf39733673e0c1b27929cc51bb7dd8d95601cebb3e42e1bf286c9fa2'
HELLO='vendor/etc/init/android.hardware.health@2.1-service.rc'
def private_lxc():
    earlier=checked(H/'runtime.sh','6e3ef065b39899c487cc340b46f2c8f99da7a99a9f1abba71143de3d2004c893').decode()
    guest=checked(H/'guest.sh','e4b05d6208c1400a3bdc79a8074310350c76de0876ce36d3820e20e01347065c').decode()
    script=edit(earlier,'80bfb042a316740c3b5e15a90812a9991436d1951d4464fb64164b9642d619db',CH)
    script=edit(script,'$(stat -c %a "$stage")" = 700','$(stat -c %a "$stage")" = 755')
    script=edit(script,'|wc -l)" = 220','|wc -l)" = 224')
    script=edit(script,'cat "$pkg/scope.conf" >>"$config"','''echo "'''+PROFILE+'''  $out/android.conf" |"$bb" sha256sum -s -c -
tail -n 42 "$out/android.conf" >"$defs/entries"
head -n 41 "$defs/entries"|cmp - "$pkg/scope.conf"
[ "$(tail -1 "$defs/entries")" = "lxc.mount.entry = /run/marble-halium/hardware-policy/health-capacity.so '''+QTI+''' none bind,ro,nosuid,nodev 0 0" ]
cat "$defs/entries" >>"$config"''')
    script=edit(script,'"$config")" = 42','"$config")" = 43')
    script=edit(script,'scope_entries=41','scope_entries=42')
    script=edit(script,'done < "$pkg/candidate.sha256"','''done < "$pkg/candidate.sha256"
echo "source=42|file='''+QTI+'''|device_inode=$(stat -c %d:%i "$out/health-capacity.so")"''')
    guest=edit(guest,'[ "$n" = 41 ]',r'''[ "$n" = 41 ]
q='''+QTI+r'''
[ -f "$q" ] && [ ! -L "$q" ] && [ "$(stat -c %u:%g:%a "$q")" = 0:0:644 ]
echo "'''+QH+r'''  $q"|sha256sum -s -c -
awk -v p="/$q" '$5==p {if($6!~/^ro,/||$6!~/,nosuid/||$6!~/,nodev/||$6~/,noexec/)bad=1;n++}END{exit bad||n!=1}' /proc/1/mountinfo
echo "seen=42|file=$q|state=ro|owner=0:0:644|device_inode=$(stat -c %d:%i "$q")"
grep -Fxq '    symlink /sys/class/power_supply/qcom-battmgr-bat/capacity /dev/marble-health-qcom-battmgr-capacity' '''+HELLO)
    return {'runtime.sh':script.encode(),'guest.sh':guest.encode()}
def updated_digests(data,table):
    result={}
    for k in ('before.sha256','after.sha256','installed.digests'):
        rows=[x.split('  ') for x in data[k].decode().splitlines()]
        revised={('/'+p if '/'+p!=material.IDENTITY else ID):h for h,p in rows}
        count=0
        for p in revised:
            if p in table and sha(table[p][1])!=revised[p]:
                revised[p]=sha(table[p][1]);count+=1
        result[k]=''.join(h+'  '+p[1:]+'\n' for p,h in sorted(revised.items())).encode()
        need(len(revised)==len(rows) and count=={'before.sha256':7,'after.sha256':9,'installed.digests':7}[k],(k,count))
    return result
def generation(d,preview=False):
    old=original(d)
    pkgs,pins,receiver=set10.get(d)
    need((d/'input1/inputs.sha256').read_bytes()==pins['inputs.sha256'] and
         (d/'input1/invoke.sh').read_text()==receiver,'transmitted inventory')
    if preview:
        cache,=re.findall(r'^input=(mbl-clean10[.]\w{8})$',(d/'input1/run.log').read_text(),re.M)
    else:cache=set10.cache(d)
    # No paths or extra files from the old input cache. Use the reproduced
    # v9 recipe as a content-addressed starting point.
    prev,olditems=assemble.generated(old,'combined')
    need(sha(olditems['SHA256SUMS'])=='75c87547faca6f70e4111bd20b9e734f177447a3d2d0e418a1f4cfda0766ff09','unexpected old composition')
    items=olditems.copy()
    items.pop('SHA256SUMS')
    oldcache=assemble.archive_id(old)
    table,meta=control(d)
    objects=overlay(d)
    for k,b in objects.items():need(checked(d/'storage10'/k,sha(b))==b,k)
    for k in ('storage-init','storage','publish','trial-mounts.awk'):items[k]=objects[k]
    items['guard']=meta['guard']
    items.update(updated_digests(items,table))
    items.pop('settings'+material.IDENTITY)
    for k in (ID,'/etc/fstab'):items['settings'+k]=table[k][1]
    for k in ('regular','combined.sh','validate.sh','prepare-files.sh','layers.sh'):
        need(b'marble-trial9' in items[k],k)
        items[k]=items[k].replace(b'marble-trial9',b'marble-trial10').replace(b'trial=9|',b'trial=10|')
    for k in ('installed.lst','preflight.lst','update.lst'):
        items[k]=edit(items[k],V9.encode(),V10.encode())
    items['installed.tsv']=edit(items['installed.tsv'],b'1.hadk2.9\t'+OLD.encode(),b'1.hadk2.10\t'+NEW.encode())
    need(b''.join(row for row in items['installed.tsv'].splitlines(True) if not row.startswith(b'gpg-pubkey\t'))==pins['expected.tsv'],'all installed versions')
    need(len(items['preflight.lst'].splitlines())==795 and {x[10:] for x in items['preflight.lst'].decode().splitlines()}=={k[5:] for k in pkgs},'preflight set')
    # Capture the four additional inputs from the *new* mount-android tree;
    # do not copy these from either the live LXC namespace or the host RPM.
    items['android.sh']=edit(items['android.sh'],b'tar -cf "$w/source.tar" "$@"',b'''tar -cf "$w/source.tar" "$@" vendor/lib64/hw/android.hardware.health@2.0-impl-2.1-qti.so \\
      vendor/etc/vintf/manifest_ukee.xml odm/etc/vintf/manifest_marble.xml vendor/etc/vintf/manifest/android.hardware.health@2.1.xml''')
    cfg=edit(items['configure.sh'].decode(),'view=$w/android-inputs','view=$w/try/view')
    marker="echo 'configuration_revert=verified|live_config_unmodified=1|android_init=not_executed'"
    report=json.loads(objects['storage.json'])
    wrapper=report['published']['/usr/libexec/marble-policy-launch/prepare.sh']['sha256']
    extension=edit((here/'prepare10.inc').read_text(),'WRAPPER_PIN',wrapper)
    items['configure.sh']=edit(cfg,marker,marker+'\n'+extension).encode()
    # Use the existing --view-stage path contract. The production LXC
    # prefix is never executed. Only the 42 last read-only entries are used.
    items.update(private_lxc())
    items['isolate.sh']=edit(items['isolate.sh'],oldcache.encode(),cache.encode()).replace(b'/run/mbl-image9.',b'/run/mbl-estage.').replace(b'$base/isolated',b'$base/ram')
    for k,v in items.items():
        if k.endswith('.sh') or k in ('storage-init','publish','guard','storage'):subprocess.run(['sh','-n'],input=v,timeout=3,check=True)
    items['SHA256SUMS']=assemble.sha_lines(items)
    cmd=admit(prev)
    cmd=edit(cmd,oldcache,cache)
    cmd=edit(cmd,sha(olditems['SHA256SUMS']),sha(items['SHA256SUMS']))
    cmd=edit(cmd,'f20d462c1d605d58b87806fc96ed2d499905d3d032573afeba35994f0ecfa3fa',sha(pins['inputs.sha256']))
    cmd=cmd.replace('/run/mbl-image9.XXXXXXXX','/run/mbl-estage.XXXXXXXX').replace('/run/mbl-image9.????????','/run/mbl-estage.????????')
    cmd=cmd.replace('$work/isolated','$work/ram').replace('[ ! -e /marble-trial9 ]','[ ! -e /marble-trial10 ]')
    need(cmd.count('mbl-estage')==3 and cmd.count('$work/ram')==3,'path')
    need('mount --make-rprivate /' in items['isolate.sh'].decode() and b'--nodeps' not in items['isolate.sh'] and
         b'--notriggers' not in items['isolate.sh'] and b'--noscripts' not in items['roundtrip.sh'],'install mode')
    subprocess.run(['sh','-n'],input=cmd.encode(),check=True)
    return cmd,items
def main():
    os.umask(0o077)
    d=Path(sys.argv[1]).resolve()
    if len(sys.argv)==2:
        cmd,items=generation(d,True)
        print(len(items),sha(cmd.encode()),sha(items['SHA256SUMS']))
        for name in ('before.sha256','installed.tsv','installed.digests','after.sha256','publish','storage-init','configure.sh'):
            print(name,len(items[name].splitlines()),sha(items[name]))
        return 0
    need(len(sys.argv)==5 and sys.argv[2]=='--tmpfs' and re.fullmatch(r'case[0-9]+',sys.argv[3]),'mode')
    body=generation(d)
    with use(assemble,generated=lambda root,mode:body):
        return assemble.run(d,'combined',sys.argv[3],Path(sys.argv[4]))
if __name__=='__main__':sys.exit(main())
