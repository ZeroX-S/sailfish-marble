"""Offline Halium/HADK staging gate for the existing hadk2 evidence set.

It joins the verified kernel staging, Android second-stage init, Health
registration, package transaction and private root evidence. It never connects
to the phone, starts a kernel, flashes a partition or changes audio.
"""
from pathlib import Path
import hashlib,json,re,sys
def need(ok,msg):
    if not ok: raise ValueError(msg)
def read(path):
    need(path.is_file() and path.resolve()==path,path)
    return path.read_text()
def load(path):
    return json.loads(read(path))
def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()
def main(root):
    root=Path(root).resolve()
    need(root.name=='halium-loops-20261219','halium staging root')
    boot='717ffe79-92d6-44ea-80ed-e52a7fd3abc7'
    summary=load(root/'summary.json')
    trans=load(root/'transaction.json')
    runtime=load(root/'runtime10.json')
    delivery=load(root/'delivery-full.json')
    image=load(root/'first-image.json')
    combined=load(root/'root-session/combined1.json')
    verified=load(root/'root-session/verified1.json')
    restored=load(root/'root-session/restored.json')
    audit=load(root/'root-session/audit.json')
    kernel_gate=load(root.parent/'kernel-power-20261219/hadk2-offline-gate.json')
    need(summary['boot']==trans['boot']==runtime['proof']==delivery['device']['boot']==boot,'boot identity')
    need(kernel_gate['release']=='7.2.8-marble-hadk2' and kernel_gate['modules']==1393 and
         kernel_gate['imports']==58501 and kernel_gate['crc_mismatches']==0 and
         kernel_gate['physical_boot'] is False and kernel_gate['phone_install'] is False,'kernel gate')
    need(summary['audio']==11 and delivery['device']['audio_candidate']==11 and
         audit['root']['audio']==11,'audio candidate')
    need(summary['isolated_init'] and summary['readbacks']==4 and
         summary['registration_observed_s']==[0.67,0.69],'health registration')
    need(runtime['scope'].startswith('private Android 12.1 second-stage init') and
         runtime['package']['nevra']=='adaptation-marble-init-policy-0.1-1.hadk2.10.aarch64' and
         runtime['package']['repeated'] and runtime['package']['scriptlets']==0 and
         runtime['negative_controls']==40 and runtime['stock_rejected']==2 and
         runtime['production_changed'] is False and runtime['release_ready'] is False,'init policy')
    need(trans['board_package_count']==49 and trans['packages_checked']==50 and
         trans['kernel_modules']==1393 and trans['libhybris']==6 and
         trans['scriptlets_enabled'] is False and trans['production_changes'] is False and
         trans['release_ready'] is False,'package transaction')
    need(delivery['software_input_count']==795 and delivery['archive_components']==43 and
         delivery['hardware_components']==49 and delivery['all_payloads_rehashed'] and
         delivery['post_install_triggered'] and delivery['production_rollback_validated'] is False and
         delivery['release_accepted'] is False,'delivery scope')
    need(image['builds']==2 and image['first_start']['early_modules']==19 and image['storage_only']['early_modules']==19 and image['exact_reverse'] and
         image['signed'] is False and image['trial_boot'] is False and
         image['physical_rollback'] is False and image['system_modified'] is False,'boot artifact scope')
    need(combined['entries']==37236 and combined['annotation_count']==7861 and
         combined['rpm']['rpm_count']==795 and combined['physical_boot'] is False and
         combined['rollback_on_device'] is False and combined['release_ready'] is False,'root archive')
    need(verified['paths']==37236 and verified['attributes']==7861 and
         verified['hardware_kernel_modules']==1393 and verified['physical_boot'] is False and
         verified['physical_install'] is False and verified['release_accepted'] is False,'root readback')
    need(restored['entries']==184 and restored['whole_fixture_identical'] and
         restored['physical_install'] is False and restored['physical_rollback'] is False,'ext4 rollback')
    need(audit['host_changes'] is False and audit['physical_boot'] is False and
         audit['release_accepted'] is False and audit['stable_processes']==7,'audit scope')
    prod=summary['production']
    need(prod['boot']==boot and not prod['ready'] and
         {'post_data_returned','no_bootctl_retries','ipa_no_restarts','health_no_waits',
          'firmware_handoff','both_post_data_paths'}<=set(prod['pending']),'production blocker')
    out=dict(run='20261220-hadk2-halium-staging-gate',boot=boot,
       kernel=kernel_gate,health_registration_s=summary['registration_observed_s'],
       init_policy_nevra=runtime['package']['nevra'],board_packages=trans['board_package_count'],
       software_inputs=delivery['software_input_count'],root_entries=combined['entries'],
       root_attributes=combined['annotation_count'],ext4_subset=restored['entries'],
       audio_candidate=11,production_ready=False,production_changed=False,
       physical_boot=False,phone_install=False,flash=False,release_accepted=False,
       remaining_production_pending=prod['pending'])
    print(json.dumps(out,ensure_ascii=False,sort_keys=True,indent=2))
if __name__=='__main__':
    main(sys.argv[1])
