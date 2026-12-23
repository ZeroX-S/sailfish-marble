"""Bind the release matrix to the independently replayable v10 records."""
from pathlib import Path
import sys,json,re,hashlib
def need(v,key):
    if not v: raise ValueError(key)
def summarize(d):
    def load(name):return json.loads((d/name).read_text())
    checks=load('proof.json')
    isolated=load('runtime10.json')
    rpm=load('transaction.json')
    gate=load('first-gate.json')
    rom=load('first-image.json')
    clean,first,upgrade=[load(k+'.json') for k in ('clean10','jobs10','switch10')]
    t=upgrade['tests'][0]
    actual=checks['production'][-1]
    need(not any(test['ready'] for test in checks['production']) and actual['pending_jobs']==[2]*4,'current')
    need(rom['builds']==2 and rom['exact_reverse'] and not rom['trial_boot'],'volatile evidence')
    need(rpm['updated']==isolated['package']['sha256'] and rpm['transaction']['restored_entries']==784,'package')
    need(gate['fixture_only'] and not gate['trial_boot_accepted'] and gate['checks_per_boundary']['installed']==105,'fixture')
    need(len({r['tests'][0]['run'] for r in (clean,first,upgrade)})==3 and all(
        r['boot']==checks['boot']==rpm['boot']==isolated['proof'] and r['scriptlets'] and r['triggers'] and
        not r['release_ready'] and not r['original_system_modified'] and r['unresolved_rpm_lines']==40 and
        r['tests'][0]['rollback']['restored_previous_headers']==796 and r['tests'][0]['mounted_entries']==42
        for r in (clean,first,upgrade)),'fresh trials')
    need(first['tests'][0]['first_start']==t['first_start'] and not t['first_start']['selected_failed'],'first start')
    need(t['direct_policy']['versions']==[10,9,10,9,10] and t['direct_policy']['triggers_enabled'],'upgrade')
    end=(d/'cleanup.log').read_text()
    need('observed_os_packages=54d65b6a3caea6884d966c989b9713c8ba9f5d3db40b0644467c538a0f2029a3' in end
          and 'cache_released=1|input='+clean['cache']+'|rpm_files=795' in end and 'screen=4\n' in end
          and end.count('.ko: OK')==6 and 'audio11=preserved|top_legacy=Y|tdm_endpoint=2|pulse=14539|lipstick=14607' in end
          and end.endswith('production_root=unchanged|temporary_mounts=0|candidate_installed=0\n'),'cleanup')
    latest=(d/'finish.log').read_text()
    need(latest.endswith('end='+checks['boot']+'\n') and 'prior_lines=' in latest,'live sample')
    import runpy
    progress=runpy.run_path(str(Path(__file__).resolve().parent.parent/'progress.py'))
    observed=progress['evaluate'](latest,checks['boot'],'1417')
    need(not observed['ready'] and observed['pending_jobs']==[2]*4 and observed['boot_errors']>0 and observed['health_wait']>0,'actual state')
    return dict(boot=checks['boot'],audio=11,revision=10,production=observed,isolated_init=True,
        readbacks=isolated['readbacks'],registration_observed_s=[run['registration_observed_s'] for run in isolated['tests']],
        v9_s=isolated['v9_seconds'],read_only_mounts=t['mounted_entries'],first_boot_jobs=len(t['first_start']['selected_queue']),
        first_boot_repeat_jobs=t['first_start']['observed_repeat_tasks'],direct_upgrade=t['direct_policy']['versions'],
        rpm_header_count=t['installed_total'],fresh_packages=clean['package_count'],installs=3,scriptlets=True,first_start_trials=2,
        pre_boot_unresolved_rows=clean['unresolved_rpm_lines'],package=isolated['package']['sha256'],
        paired_ram=rom['first_start']['transport']['transport_sha'],offline_reverse=rom['exact_reverse'],
        physical_rollback=False,real_boot_tested=False,production_deployment=False,current_headers=799,
        signed=False,release_approved=False)
if __name__=='__main__':print(json.dumps(summarize(Path(sys.argv[1]).resolve()),sort_keys=True,indent=2))
