#!/usr/bin/env python3
"""Use bounded package indexes, the two boot logs and the recorded SHA-256.
This fast path deliberately does not reread a test disk or the RPM payload set.
"""
import hashlib,sys,runpy,json
from pathlib import Path
here=Path(__file__).resolve().parent
comb=runpy.run_path(str(here/'combined/verify.py'))
sig=runpy.run_path(str(here/'signatures/catalog.py'))
check=comb['check']
def read(path):return json.loads(path.read_text())
def verify(w):
    d=w/'combined-20261219'
    result=comb['verify'](d)
    b=d/'boot1'
    vals=read(b/'boot.json')
    image=d/'lab10-qemu.ext4'
    check(image.stat().st_size==2304*1024**2 and not image.is_symlink(),'image length')
    check((d/'export.log').read_text().splitlines()[-1]==vals['root']+'  '+image.name,'export')
    check(vals['root']=='cc0e3749220f3808da9833ef6d785f01adfc7eea6c34dc180bb198cb6933f84a','root identity')
    check(vals['kernel']=='5a6c14eb70697d5e1483cdae6019ab031ef87d9ce1cf4637161006105478fde0' and
          vals['initramfs']=='27a2cdfa4bba27f693a54c9dce4c2107124025f9008e449f5173f28785641502' and
          vals['fit']==comb['boot']['pins']['p4'][1],'transport')
    check(not vals['hardware_service_activation'] and not vals['physical'] and vals['boots']==2 and
          vals['modules']==1393 and vals['inventory']==796,'test scope')
    comb['exact']((b/'setup.log').read_text(),'fixture_created=pass','fixture_result=0')
    logs=[(b/f'boot{i}.log').read_text() for i in (0,1)]
    check(logs[0]!=logs[1],'repeated log')
    for s in logs:comb['boot']['valid'](s)
    check(dict(result,boot=vals,negative_checks=9)==read(d/'verified.json'),'combined summary')
    s=w/'signatures-20261219'
    rec=sig['catalog'](s)
    check(read(s/'catalog.json')==rec,'index replay')
    original=read(s/'complete.json')
    check(original['repos']==rec['repos'] and original['repository_key']==sig['v']['anchor'],'root key')
    check(hashlib.sha256((s/'known.asc').read_bytes()).hexdigest()=='13b38d7c85e4e2e6a8c636253d21406dda81e4457d24f79f59d4ee2c2eb71120','phone public key')
    check(len(rec['packages'])==742 and rec['total_bytes']==459903955,'RPM inventory')
    materialized=read(s/'materialized.json')
    check(len(materialized['packages'])==742 and materialized['totals']==original['totals'],'package receipts')
    delta=[]
    for row,item in zip(rec['packages'],materialized['packages']):
        check(item==dict(rpm_header=row['combined'],sha256=row['sha256']),'signed catalog mapping')
        if row['combined']!=row['handset']:delta.append(row['nevra'][0])
    check(delta==['jolla-developer-mode'],'unaccounted header drift')
    check(not original['private_packages_signed'] and not original['single_rpm_signature_checked'],'scope')
    phone=w/'standalone-20261219'
    quiet=(phone/'marble-quiet-20261219-053328.log').read_text().splitlines()
    check(quiet[0]=='boot='+original['boot'] and quiet[-1]=='end='+original['boot'],'audio boot')
    check(set(quiet[1:7])=={n+'.ko: OK' for n in ('q6apm-dai','q6apm-lpass-dais','q6prm-clocks','snd-q6apm','snd-soc-aw88261','snd-soc-sc8280xp')},'audio11 payload')
    comb['exact']('\n'.join(quiet),'display=s "off"','kernel=7.2.8','system_failed=0','suspend_success=0',
                  'audio11=preserved|top_legacy=Y|tdm_endpoint=2|pulse=14539|lipstick=14607','ssu_version=VERSION_ID=5.3.0.26')
    check((phone/'confirm-final.sh').read_bytes().startswith((here.parents[1]/'parity/probe-preserved-audio11.sh').read_bytes()),'probe identity')
    return dict(audio_candidate=11,audio_hashes=6,phone_boot=original['boot'],scope='index-and-transaction-records',package_receipts=742,phone_header_changes=delta,
                repos=len(rec['repos']),boot_logs=2,booted_on_device=False,root_disk_rehashed=False,
                signatures_reexecuted=False,all_payloads_rehashed=False,rollback_file_counts=[23406,25866])
if __name__=='__main__':print(json.dumps(verify(Path(sys.argv[1]).resolve()),indent=2,sort_keys=True))
