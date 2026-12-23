"""Recompute the package owners for the holes in the full -Va run.
Identical output alone is insufficient: check the new RPM providers as well.
"""
import runpy
from collections import Counter,defaultdict
from assemble import *
def compare(d):
    _,_,_,packages=catalog(d)
    previous=d.parent/'standalone-20261219'
    ref=json.loads(checked(previous/'defaults.json','85a1aa94821da477464277beb7e26e77938a59d18016cce4467969d81921d02f'))
    old={x['name']:x for x in json.loads(checked(previous/'inventory.json','2a410b71ed446357eeeee205076917ba1e2d128ee8d2fced05cbd87f2d556e56'))['assembly']}
    rows=[x['row'] for x in ref['classification']]
    digest=sha(text_lines(rows))
    need(digest=='dac511751f1c4b982652dd4c1bc1de3aa815dea2ebff308767175cef04b7b74d','reference -Va')
    for i in (8,9):
        lines=(d/f'case{i}/run.log').read_text().splitlines()
        start=lines.index('verify=1|rows=40|hash='+digest)
        stop=lines.index('end_verify=1')
        need(lines[start+1:stop]==rows,'changes')
        need('installed_release=checked|input_files=99|defaults=2' in lines and
             'journal=0:190:2755|machine_id_bytes=0' in lines,'actual defaults')
        need('filecap=usr/bin/timed|value=' in lines and 'filecap=usr/sbin/mms-engine|value= cap_net_admin=ep' in lines,'file capabilities')
    target={s.split()[-1] for s in rows}
    providers=defaultdict(list)
    modules=0
    for name,r in packages.items():
        tags=read_package(d.parent,r)
        for (p,m,t,h,flags),user,group in zip(rpm_files(tags),tags(1039),tags(1040),strict=True):
            if p.startswith('/lib/modules/7.2.8-marble-hadk2/') and p.endswith('.ko'):
                need(name=='kernel-adaptation-halium-marble-hadk2' and len(h)==64 and not flags&64,p)
                modules+=1
            if p not in target:continue
            need(name in old and r['sha256']==old[name]['sha256'],name)
            providers[p].append(dict(name=name,sha=h,user=user,group=group,ghost=bool(flags&64)))
    need(modules==1393 and len(providers)==39,'modules/paths')
    api=runpy.run_path(str(here.parent/'standalone/verify-defaults.py'))
    findings=api['classify'](rows,providers)
    need(findings==ref['classification'],'owner change')
    for key in ('user-managerd','systemd','timed-qt5','mms-engine','adaptation-marble-halium-cover-alpha'):
        need(packages[key]['sha256']==old[key]['sha256'],key)
    sums=sha(text_lines(h+'  '+k[1:] for k,h in sorted(ref['expected_new_root'].items())))
    for n in (8,9):
        need(sums+'  defaults.sha256' in (d/f'case{n}/SHA256SUMS').read_text().splitlines(),'shipped defaults')
    return dict(boot=LIVE,records=len(rows),old_owners_equal=True,affected_paths=len(target),issue_classes=Counter(f['category'] for f in findings),
        owned_kernel_modules=modules,unexpected_module_deltas=0,defaults_verified=ref['expected_new_root'],rpm_check_exit=1,
        mms_file_capability='cap_net_admin=ep',timed_file_capability='',timed_deferred=True,
        fingerprint_ownership_verified=True,applied_live=False,all_deltas_cleared=False)
if __name__=='__main__':
    print(json.dumps(compare(Path(sys.argv[1]).absolute()),sort_keys=True,indent=2))
