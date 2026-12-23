#!/usr/bin/env python3
"""Carry the verified first-start defaults forward and test both job paths
in a throw-away full install, keeping the earlier storage-only records intact.
"""
import sys,os,re,json,subprocess,tempfile
from pathlib import Path
import full10,volatile,gate10
from full10 import here,edit,need,checked,sha,material,original,assemble
from transaction import trial, ID
from set10 import use
OLD_START='2955b713a5af0b772c6a22102920be7570592888040f9ebf9747d9784566ec9a'
START='11cad26d4c755be9fb717e1a7ebc4e029a81de7a1d7334dfc465b393d3dfd9ce'
SOURCE='5c641ae62b9c3d1ee6c2f4e111380d54ccd216f860c99bff5fae3cb2ea149b06'
SHA='c37852b7d51650fa3622ecacc4a2e3e6e4e4d4507d87da3f9fd55d39b9ff2fe0'
STAMP='4d2a57f35970185466ae344f513a9904a6d735e854d3e17eb75928e6fcc646a7'
PROGRAM='/usr/libexec/marble-startup/start-hwc2-session.sh'
def revised(d,files):
    prev=d.parent/'first-boot-20261219'
    original=json.loads(checked(prev/'candidate.json',STAMP))
    need(original['old_start']==OLD_START and original['new_start']==START and not original['existing_user_membership_changed'],'same launch')
    launch=checked(prev/'candidate/start-hwc2-session.sh',START)
    early=checked(prev/'candidate/early',original['sha256']['early']).replace(b'marble-trial9',b'marble-trial10')
    old=files['publish'];path=PROGRAM[1:].encode()
    start=old.index(b'    put '+path+b' 755 ')
    before=old[start:].split(b'\n',1)[1].split(b'\nMARBLE_TEXT_',1)[0]+b'\n'
    need(sha(before)==OLD_START and sha(files['storage-init'])==SOURCE,'exact source')
    put=edit(old,before,launch)
    put=edit(put,OLD_START.encode()+b'  '+path+b'\n',START.encode()+b'  '+path+b'\n')
    field=path+b' 0:0:755:1:'
    put=edit(put,field+str(len(before)).encode()+b'\n',field+str(len(launch)).encode()+b'\n')
    init=edit(files['storage-init'],old,put)
    anchor=b'marble_publish_trial || rescue trial-compat\n'
    init=edit(init,anchor,anchor+early)
    need(init.count(START.encode())==1 and init.count(launch)==1 and b'marble-trial9' not in init and
         init.index(early)<init.index(b'bb touch /run/marble-hardware') and b'--groups users,privileged,mtp --create-home' in launch,'selected stage')
    for b in (init,early,put,launch):subprocess.run(['sh','-n'],input=b,check=True)
    return {'storage-init':init,'publish':put,'early':early,'start-hwc2-session.sh':launch}

def evidence(d,inputs):
    table,rules,pkgs,libs,mounts=inputs
    entry=table[PROGRAM]
    need(entry['sha256']==OLD_START,'published start')
    table=dict(table)
    table[PROGRAM]=dict(entry,sha256=START,bytes=7686)
    # The nine jobs and their four critical clients must have precisely the
    # same hashes and sizes as the original, previously checked packages.
    script=checked(d.parent/'first-boot-20261219/runtime-witness.sh','bd8c06b25eb1562e98dd27db606597fa48ea6456949fbaf7ee5f61b36c5f1fce')
    source=json.loads(checked(d.parent/'first-boot-20261219/inputs.json','04b9b18b4d33e1a1537e04574e5ebbf999d7f5cce67ffb413e0aab1d66890ffb'))
    _,_,_,packages=assemble.catalog(original(d))
    for k,v in source['safeguards'].items():
        if not (k.startswith('/usr/lib/oneshot.d/') or k in ('/usr/bin/oneshot','/usr/bin/groupadd-user','/usr/bin/timed','/usr/sbin/mms-engine')):continue
        need(k not in table and (v['sha256']+'  '+k+'\n').encode() in script and v['name']!='adaptation-marble-init-policy',k)
        pkg=packages[v['name']]
        need(pkg['header']==v['header'],'job owner')
        t=assemble.read_package(d.parent,pkg)
        size,=[n for row,n in zip(assemble.rpm_files(t),t(1028),strict=True) if row[0]==k and row[3]==v['sha256']]
        table[k]=dict(bytes=size,mode='%o'%v['mode'],sha256=v['sha256'])
    need(len(table)==105,'extended collection')
    return table,rules,pkgs,libs,mounts

def generation(d):
    cmd,data=full10.generation(d)
    pin=sha(data.pop('SHA256SUMS'))
    cand=revised(d,data)
    prev=d.parent/'first-boot-20261219/case5'
    pins={k:h for h,k in (ln.split() for ln in checked(prev/'SHA256SUMS',SHA).decode().splitlines())}
    for k in ['run-jobs.sh','inside.sh',*(key for key in pins if key.startswith('tests/'))]:
        b=checked(prev/k,pins[k])
        data[k]=b.replace(b'marble-trial9',b'marble-trial10').replace(b'/run/mbl-image9.????????/isolated/',b'/run/mbl-estage.????????/ram/')
    data['job-publish.sh']=checked(prev/'publish-test.sh',pins['publish-test.sh'])
    data['run-jobs.sh']=edit(data['run-jobs.sh'],b'cp guard publish storage-init early publish-test.sh "$c/"',
           b'cp guard publish storage-init early "$c/"\ncp job-publish.sh "$c/publish-test.sh"')
    full=cand['start-hwc2-session.sh']
    section=full[full.index(b"uid=$(awk "):full.index(b'if systemctl is-active --quiet start-user-session.service')]
    # The root guard is tested separately, before the private job exercise.
    # It remains mandatory in the published version of the launch script.
    no_block_devices=edit(section,b'/usr/libexec/marble-official/assert-lv /home home\n',b'')
    need(data['tests/fixed-user.sh'].split(b'exit 56; }\n',1)[1]==no_block_devices,'matching user setup')
    need(data['tests/media-alias.sh'] in cand['start-hwc2-session.sh'],'published link helper')
    need(b'--no-new-privs' in data['inside.sh'] and data['inside.sh'].count(b'/run/mbl-estage.????????/ram/')==2,'sandbox')
    need(data['inside.sh'].split(b'#!/bin/sh')[0] in data['isolate.sh'],'job privilege boundary')
    data['combined.sh']=edit(data['combined.sh'],b'. "$base/android.sh"\n',b'(. "$base/run-jobs.sh")\n. "$base/android.sh"\n')
    for k in ('storage-init','publish','early'):data[k]=cand[k]
    for k,b in data.items():
        if k.endswith('.sh'):subprocess.run(['sh','-n'],input=b,check=True)
    data['SHA256SUMS']=assemble.sha_lines(data)
    return edit(cmd,pin,sha(data['SHA256SUMS'])),data
def prep(d,emit):
    cand=revised(d,volatile.overlay(d))
    profile=evidence(d,gate10.expected(d))
    script=gate10.script(d,profile).encode()
    cand['trial-witness.sh']=script
    job=checked(trial.parent/'first-boot/condition.sh','28c166c5d6eb7681ea3e04a94f81e625036ce9a3116d808b20e50ebc401f28c5')
    cand['job-reader.sh']=edit(job,b'b=$(cat /proc/sys/kernel/random/boot_id)',b'''b=$(cat /proc/sys/kernel/random/boot_id)
[ -f /etc/marble-trial10 ] && [ ! -L /etc/marble-trial10 ]
echo "'''+profile[1][ID].encode()+b'''  /etc/marble-trial10" |sha256sum -c - >/dev/null''')
    dest=d/'first10'
    if emit:dest.mkdir()
    for k,b in cand.items():
        p=dest/k
        if emit:p.write_bytes(b)
        need(checked(p,sha(b))==b,k)
    return cand
def main():
    os.umask(0o077)
    d=Path(sys.argv[2]).resolve()
    need(d.name=='halium-loops-20261219' and os.getuid()!=0,'folder')
    if sys.argv[1] in ('--prepare','--check'):
        content=prep(d,sys.argv[1]=='--prepare')
        cmd,data=generation(d)
        need(content['storage-init']==data['storage-init'] and content['publish']==data['publish'],'content')
        print(json.dumps(dict(loaded=False,source_init=SOURCE,files={k:sha(v) for k,v in content.items()},
               invocation=sha(cmd.encode()),manifest=sha(data['SHA256SUMS']),user_change='new-private-account-only',
               trial_boot=False,hold_preserved=True),indent=2,sort_keys=True))
    else:
        need(len(sys.argv)==5 and sys.argv[1]=='--tmpfs' and re.fullmatch('case[0-9]+',sys.argv[3]),'mode')
        setup=generation(d)
        need((d/'first10/storage-init').read_bytes()==setup[1]['storage-init'],'profile')
        with use(assemble,generated=lambda root,mode:setup):
            sys.exit(assemble.run(d,'combined',sys.argv[3],Path(sys.argv[4])))
if __name__=='__main__':main()
