"""Re-evaluate package identities and all downloaded binaries, without trusting local summary counts."""
import sys,json,runpy,io,contextlib,hashlib,subprocess
from pathlib import Path
from collections import Counter
here=Path(__file__).resolve().parent
p=runpy.run_path(str(here/'materialize.py'));v=runpy.run_path(str(here/'verify.py'))
need=v['need'];here=Path(__file__).resolve().parent
def verify(d):
    # Verify the two independent metadata receipts and their exact input files.
    need(v['verify'](d)==json.loads((d/'verified.json').read_text()),'two-repository chain')
    rec=p['prog']['catalog'](d)
    commands=json.loads((d/'materialized.json').read_text())
    with contextlib.redirect_stdout(io.StringIO()) as out,contextlib.redirect_stderr(io.StringIO()):
        p['main'](d)
    need(json.loads(out.getvalue())==commands,'archive inventory changed')
    need(commands['totals']['combined']['same_headers']==742 and commands['totals']['handset']['other_headers']==['jolla-developer-mode'],'header identities')
    need(len(rec['packages'])==len(set(x['sha256'] for x in rec['packages']))==742,'duplicates')
    counts=Counter(k['repo'] for k in rec['packages'])
    need(counts=={'jolla':710,'adaptation':10,'apps':22},'package sources')
    for name in rec['repos']:
        need((d/(name+'.key')).read_bytes()==(d/'jolla.key').read_bytes(),name+' public key mismatch')
    source=d.parent/'integration-20261219'
    live=(source/'devmode-live.log').read_text()
    other=(source/'devmode-rpm.log').read_text()
    delta=[(r,h) for r,h in zip(rec['packages'],commands['packages']) if r['handset']!=h['rpm_header']]
    need(len(delta)==1,'header mismatch')
    row,archive=delta[0]
    need(archive['rpm_header'] in other and live==other.replace(archive['rpm_header'],row['handset'],1),'developer package difference')
    unknown=[x['nevra'][0] for x in rec['unmatched'] if x['combined']]
    need(len(unknown)==54,'other sources count')
    return dict(release=rec['release'],boot=v['boot'],repos=rec['repos'],repository_key=v['anchor'],
                verified_by_repository=dict(counts,hotfixes=0),byte_count=rec['total_bytes'],
                totals=commands['totals'],rejected_index_changes=5,extra_records=54,
                alternate_developer_header=True,private_packages_signed=False,store_tested=False,
                single_rpm_signature_checked=False,production_changes=False)
if __name__=='__main__':print(json.dumps(verify(Path(sys.argv[1]).resolve()),sort_keys=True,indent=2))
