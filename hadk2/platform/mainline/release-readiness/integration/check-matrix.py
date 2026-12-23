"""Verify links and exact checklist to evidence coverage. No device or network I/O."""
from pathlib import Path
from collections import Counter
import re,sys,json,csv
if not __debug__:sys.exit('assertions required')
here=Path(__file__).resolve().parent
base=Path(sys.argv[1]);w=base.parent
def load(p):return json.loads(p.read_text())
m=load(base/'matrix.json')
facts=load(base/'verified.json')
plan=load(here.parents[1]/'parity/plan.json')
assert facts==plan['execution']['integration_20261219']
assert m['boot']==facts['physical']['boot'] and m['candidate']==facts['kernel']['kernel']
assert not m['release_accepted'] and not facts['production_rollback_tested']
assert len(m['areas'])==19 and len(plan['domains'])==18
assert {r['id'] for r in m['project']}=={r['id'] for r in plan['features']}
lines={r['line'] for r in m['hadk']}
assert len(lines)==25 and set().union(*(set(row['checklist'].split(',')) for row in m['areas']))-{'-'}==lines
for key,count in [('hadk',25),('project',80)]:
    assert len(m[key])==count
    assert Counter(row['result'] for row in m[key])==m['totals'][key]
    for r in m[key]:
        ref=(base/r['evidence']).resolve()
        assert ref.is_file() and ref.is_relative_to(w.resolve()),ref
        assert r['detail'] and r['origin']
files=[base/'RESULT.md',base/'MATRIX.md',base/'monitor/RESULT.md',here/'README.md']
files.extend(w/(name+'-20261219')/'RESULT.md' for name in ('board-packages','kernel-power','boot-candidate','hybris-full'))
g=w/'graphics-handoff-20261219'
assert load(g/'verified.json')==plan['execution']['graphics_20261219']
gpu=load(g/'reproducible.json')
assert gpu==plan['execution']['graphics_revision2']
assert {k:gpu[k] for k in m['gpu_private_test']}==m['gpu_private_test']
files.extend([g/'RESULT.md',here.parent/'graphics/README.md'])
files.extend([w/'rescue-20261219/RESULT.md',here.parent/'kernel/rescue/README.md',w/'heartbeat-20261219/RESULT.md',here.parent/'heartbeat/README.md'])
assert plan['execution']['rescue_20261219']==load(w/'rescue-20261219/verified.json')
assert plan['execution']['iphb_20261219']==load(w/'heartbeat-20261219/verified.json')
assert m['iphb_confirmed_scope']=='awake-only' and m['usb_rescue_lab']['scenarios']==12
roll=w/'release-staging-20261220/retained/usb-lab-20261219-rollback'
modes=w/'mtp-20261219'
files.extend([w/'usb-archive-20261220/RESULT.md',modes/'RESULT.md',here.parent/'mtp/README.md'])
# The archive retained both independent summaries, without their serial logs.
first=load(roll/'verified.json')
second=load(roll.parent/'usb-lab-20261219-repeat4/proof.json')
assert second['candidate']==first['candidate']
assert first['transaction']['synthetic_home_sha256']!=second['transaction']['synthetic_home_sha256']
assert all(first['transaction'][k]==second['transaction'][k] for k in first['transaction'] if k!='synthetic_home_sha256')
assert not first['physical_boot'] and not first['physical_usb'] and not first['production_rollback_accepted']
assert load(roll/'verified.json')==plan['execution']['rollback_20261219']
assert m['recovery_repetitions']==load(roll/'repeated.json')==plan['execution']['rollback_repeat_20261219']
assert m['usb_mode_lists']==load(modes/'verified.json')==plan['execution']['usb_modes_20261219']
for relative in ('sleep-20261219','filesystems-20261219','quota-20261219'):
    files.append(w/relative/'RESULT.md')
for relative in ('kernel/sleep','kernel/filesystems','quota'):
    files.append(here.parent/relative/'README.md')
for ref in m['system_probes'].values():assert (w/ref).is_file()
assert plan['execution']['phone_quota_20261219']==load(w/'quota-20261219/verified.json')
assert plan['execution']['android_usb_20261219']==load(w/'mtp-20261219/boundary.json')
assert plan['execution']['guest_filesystems_20261219']==load(w/'filesystems-20261219/verified.json')
assert plan['execution']['guest_wakeup_20261219']==load(w/'sleep-20261219/verified.json')
assert plan['execution']['guest_timing_20261219']==load(w/'sleep-20261219/timing.json')
assert plan['execution']['guest_wakeup_repeat_20261219']==load(w/'sleep-20261219/repeat-202612190410.json')
assembly=plan['execution']['assembly_records_20261219']
assert assembly.keys()==m['assembly_records'].keys()
for name,ref in m['assembly_records'].items():
    assert load(w/ref)==assembly[name]
assert assembly['empty_root']['handset']['boot']==m['boot']==assembly['package_trust']['boot']==assembly['trial_layout']['source_boot']==assembly['wake_path']['boot']
als=w/'sensor-events-20261219'
files.extend([als/'RESULT.md',als/'POLICY.md',als/'INTERRUPTION.md',here.parent/'als/events/README.md'])
light=assembly['light_policy']
joint=assembly['light_joint']
assert light['boot']==joint['boot']==m['boot']==assembly['light_channel']['boot']
assert light['negative_cases']==75 and joint['negative_cases']==28 and light['audio']==11
assert light['build']['jobs']==1 and light['build']['dt2w_cases']==12 and light['build']['packaging_runs']==2
assert light['observation_points']==252 and not light['loaded_into_production'] and not light['hadk98']
assert joint['assembly']['restored']==[795,754] and joint['assembly']['upgraded']==48 and not joint['real_boot']
assert joint['post']['cache_time_zero']==7 and joint['post']['audio_files']==6 and not joint['real_rollback']
handoff=w/'init-handoff-20261219'
files.extend([handoff/'RESULT.md',here/'android-init/handoff/README.md'])
owners=assembly['android_owners'];healthproof=assembly['private_ihealth'];stage=assembly['android_dispatch']
assert owners['boot']==healthproof['boot']==stage['boot']==m['boot']
assert owners['candidate']==3 and owners['restored_per_trial']==41 and len(owners['trials'])==2
assert owners['matching_actions']==[18,12,8] and not owners['release_ready'] and not owners['installation_tested']
assert owners['actual_boot_hal_restarting'] and owners['actual_ipacm_restarting'] and not owners['actual_health_started']
assert owners['negative_cases']==50 and stage['negative_cases']==62 and healthproof['negative_cases']==33
assert stage['files_checked']==217 and stage['service_definitions_retained']==23 and not stage['ran_android_init']
assert healthproof['registration_trials']==6 and healthproof['successful_health_queries']==12 and not healthproof['gnss_tested']
assert not healthproof['automatic_dispatch_tested'] and not healthproof['production_activated']
client=assembly['wayland_client'];calc=assembly['calculator'];picture=assembly['calc_picture']
assert m['boot']==client['boot']==calc['boot'] and client['compositor_version']==3
assert client['post']==calc['production_state'] and client['post']['retained_ahb']==assembly['display_timeline']['retained']
assert client['post']['processes_unchanged']==5 and client['post']['audio']==11 and client['post']['new_logged_ahb']==0
assert (client['actual_wayland_connections'],client['real_unattached_buffers'],client['actual_surface_commits'])==(9,19,0)
assert client['private_v3_pixels']==109220352 and client['private_v3_alpha_frames']==16
assert client['reported_refresh_mhz']==120000 and not client['physical_refresh_verified']
assert client['submitted']==122 and calc['submitted']==2967 and client['ahb']==calc['ahb']==0
assert client['negative_cases']==98 and calc['rejections']==40
assert calc['verified_processes']==11 and calc['private_focus_returns']==6 and len(calc['cover_observations'])==3
assert calc['main_frames']==1124 and calc['releases']==1476 and calc['excluded_attempts']==2
assert not any((calc['live_window'],calc['sailjail_launch'],calc['real_switcher_tested'],client['shell_replaced'],
                client['release_accepted'],client['visible_output_tested'],picture['screen_capture']))
assert picture['private_wayland_only'] and picture['source']=='calc6'
assert {r['id'] for r in m['project'] if r.get('previous_evidence',r['evidence']).endswith('graphics-client-20261219/RESULT.md')}=={'DISPLAY-01','DISPLAY-04','UX-01'}
files.extend([w/'graphics-client-20261219/RESULT.md',here.parent/'graphics/client/README.md'])
run9=assembly['init_runtime'];hooks9=assembly['init_runtime_units'];files9=assembly['init_runtime_rpm']
assert run9['boot']==hooks9['boot']==files9['boot']==m['boot'] and files9['revision']==9
assert run9['header']==files9['header'] and run9['rpm']==files9['rpm'] and run9['files']==58
assert run9['packaging_runs']==2 and run9['launcher_reversal'] and not run9['test_tools_shipped']
assert run9['lxc_runs']==6 and run9['mount_observations']==246 and run9['power_queries']==8 and run9['private_dispatch']
assert run9['negative_receipts']==146 and files9['controls']==20 and hooks9['negative_cases']==28
assert files9['roots']==2 and files9['restored']==[795,754] and files9['packages']==49 and files9['audio']==11
assert hooks9['scenarios']==8 and hooks9['hooks_unchanged']==3 and hooks9['new_missing']==0 and len(hooks9['missing'])==66
assert not any(run9[k] for k in ('real_android_init','full_configuration_started','live_switched','health_auto_via_android_init','release_accepted'))
assert not any(files9[k] for k in ('production_changes','full_assembly_scripts','real_boot','physical_rollback','release_accepted'))
assert not files9['post']['ready'] and files9['post']['pending']==run9['production']['pending']
assert {r['id'] for r in m['project'] if r['evidence'].endswith('init-runtime-20261219/RESULT.md')}=={'GNSS-01','POWER-01'}
files.extend([w/'init-runtime-20261219/RESULT.md',here/'android-init/harness/README.md'])
watch=assembly['thermal_heartbeat'];pair8=assembly['thermal_pair'];staged8=assembly['thermal_staged']
assert watch['boot']==pair8['boot']==staged8['boot']==m['boot']
assert watch['hadk2_rpm']==pair8['payload']==staged8['board_payload']
assert watch['record_controls']==101 and watch['private_heartbeats']==108 and watch['temperature_queries']==49
assert [s['first_battery_C'] for s in watch['scenarios']]==[33,None,33,None,34]
assert [s['recovered_C'] for s in watch['scenarios'][3:]]==[39,39]
assert pair8['assembly']['packages']==49 and pair8['assembly']['restored']==staged8['joint']['restored']==[795,754]
assert staged8['staging']['unchanged_header_count']==794 and staged8['staging']['activation']=='pending'
assert staged8['staging']['after']==staged8['joint']['rollback_profile']=='adaptation-marble-dsme-temperature-0.1-1.current2.aarch64'
assert staged8['rollbacks_before_after_update']==2 and staged8['audio']==11 and staged8['counters']==16
assert not any(staged8[k] for k in ('real_boot','physical_rollback','live_downgraded','release_accepted','hadk39','hadk48','hadk78'))
assert {r['id'] for r in m['project'] if r['evidence'].endswith('power-session-20261219/RESULT.md')}=={'POWER-04'}
assert {r['line'] for r in m['hadk'] if r['evidence'].endswith('power-session-20261219/RESULT.md') and r['result']=='通过' and r['observed_evidence'].endswith('boot-recheck-20261220/trend1.log')}=={'39'}
files.extend([w/'power-session-20261219/RESULT.md',here/'monitor/session/README.md'])
csd=assembly['csd_profile']
assert csd['boot']==m['boot'] and csd['controls']==82 and csd['audio']==11
assert (csd['reported_features'],csd['explicit_features'],csd['keys'],csd['removed_one_at_a_time'])==(22,20,3,44)
assert csd['defaults']==['Reboot','Suspend'] and csd['private_rpm_test'] and csd['header_count']==795
assert not any(csd[k] for k in ('installed','launched','official_masks_known','official_factory_verified','official_runin_verified','tests_executed','release_accepted'))
assert len(load(w/'csd-20261219/cases.json'))==csd['official_catalog']==61
assert (csd['ordinary_feature_candidates'],csd['runin_feature_candidates'],csd['auto_feature_candidates'])==(26,28,8)
assert [len(x) for x in csd['missing_by_step']]==[2,1,0]
assert {r['line'] for r in m['hadk'] if r.get('previous_evidence',r['evidence']).endswith('csd-20261219/RESULT.md') and r['result']=='部分'}=={'110'}
files.extend([w/'csd-20261219/RESULT.md',here.parent/'system/csd/README.md'])
gallery=assembly['gallery_index']
assert gallery['boot']==m['boot'] and gallery['post']==dict(processes_unchanged=6,installed_nevras=10,audio=11,modules=6,screen=4,production_activated=False)
assert (gallery['model_snapshots'],gallery['private_index_queries'],gallery['checked_thumbnails'],gallery['sampled_pixels'])==(32,36,16,102400)
assert [v['missing_response'] for v in gallery['cases']]==['Ready','Failed','Failed','Ready']
assert [v['rpm_rollback'] for v in gallery['cases']]==[False,True,True,False]
assert not any(gallery[k] for k in ('app_window','physical_rollback','real_home_used','normal_launcher','release_accepted'))
assert gallery['package']['packaging_repeats']==2 and not gallery['package']['signed'] and gallery['negatives']==96
assert {r['id'] for r in m['project'] if r['evidence'].endswith('gallery-20261219/RESULT.md') and r['result']=='部分'}=={'MEDIA-03'}
files.extend([w/'gallery-20261219/RESULT.md',here.parent/'video/gallery/README.md'])
rates=assembly['display_rates']
assert rates['boot']==m['boot'] and rates['live']['drm_modes']==1 and rates['live']['audio']==11
assert (rates['history_boots'],rates['historical_te_us'])==(11,[8324,8335])
assert (rates['builds'],rates['model_passes'],rates['model_round_trips'],rates['model_recoveries'])==(2,4,256,456)
assert rates['negative_receipt_cases']==76 and rates['dt_properties_restored']==4570 and rates['reversed_files']==17
assert not any(rates[k] for k in ('built_kernel','installed','opt_in','physical_switch','physical_scan_verified',
                                   'dt_byte_identical_on_remove','release_accepted','real_hardware_commands'))
assert {r['id'] for r in m['project'] if r.get('previous_evidence',r['evidence']).endswith('display-rates-20261219/RESULT.md') and r['result']=='部分' and 'observed_evidence' in r}=={'DISPLAY-02'}
files.extend([w/'display-rates-20261219/RESULT.md',here.parent/'graphics/refresh/README.md'])
early=assembly['early_kernel']
series=assembly['display_timeline']
assert early['boot']==series['boot']==m['boot']
assert early['boot_pair']==load(w/'early-log-20261219/archive.json')
assert early['boot_pair']['copies']==2 and early['boot_pair']['early_modules']==19
assert early['boot_pair']['dt']==assembly['adc_transport']['dt']
reverse=assembly['early_reverse']
assert reverse['byte_identical'] and reverse['temporary_files_removed'] and not reverse['physical_rollback']
for name in ('boot','fit'):
    assert reverse['input_'+name]==early['boot_pair'][name]
    assert reverse['restored_'+name]==assembly['adc_transport'][name]
assert reverse['unchanged_entries']==159 and reverse['reader_removed']
assert early['early_rejections']==44 and len(early['trials']['read_sets'])==5
assert not (early['physical_changes'] or early['real_early_coverage'] or early['release_accepted'])
assert not (early['boot_pair']['hardware_boot'] or early['boot_pair']['phone_install'])
assert series['retained']==early['retention']['kgsl_ahb']==282
assert series['new_records']==43 and series['with_errors']==5 and series['with_no_logged_errors']==4
assert not series['outside_windows'] and not series['hardware_fix_proven'] and not series['attributed_to_process']
assert any(r['line']=='122' and r['result']=='异常' and r.get('previous_evidence',r['evidence']).endswith('early-log-20261219/RESULT.md') for r in m['hadk'])
files.extend([w/'early-log-20261219/RESULT.md',here/'early-log/README.md'])
wd=assembly['watchdog']
assert wd['boot']==m['boot'] and wd['registered_devices']==0 and wd['dsme_watchdogs']==0
assert wd['candidate_cycles']==768 and wd['candidate_misses']==0 and not wd['physical_watchdog_armed']
assert wd['source_patches']==2 and wd['patches_reversible'] and wd['audio_candidate']==11
wh=assembly['watchdog_hardware']
assert wh['boot']==m['boot'] and len(wh['prior_android'])==2 and not wh['runtime_uid_known']
assert not wh['hardware_pass'] and not wd['full_kernel_built'] and not wd['release_accepted']
assert wd['candidate_pings']==1560 and wd['baseline_cycles']==12 and wd['baseline_misses']==24
assert wd['negative_evidence_tests']==48 and wd['model_passes']==4 and wd['builds']==2 and wd['firmware_calls']==0
assert any(row['line']=='55' and row['result']=='异常' and row['evidence'].endswith('watchdog-20261219/RESULT.md') for row in m['hadk'])
files.extend([w/'watchdog-20261219/RESULT.md',here.parent/'kernel/watchdog/README.md'])
progress=assembly['init_progress']
assert progress['boot']==m['boot'] and progress['negative_cases']==29 and not progress['ordinary_gate_ready']
assert progress['unique_restarting_service_pids']==16 and progress['stable_core_processes']==4
assert progress['pending']==load(base/'boot-readiness-progress.json')['android']['pending']
assert len(progress['pending'])==6 and progress['total_waits_per_interface']==29
assert [item['markers_present'] for item in progress['observations']]==[4,4]
pack=assembly['init_package']
delivery=assembly['init_joint']
assert pack['boot']==delivery['boot']==m['boot']
assert pack['payload_files']==52 and pack['scriptlets']==pack['compilers']==0
assert pack['host_inputs']==217 and pack['standalone_rejections']==[14,16]
assert pack['packaging_runs']==2 and pack['sha256']==delivery['policy_sha256']
assert not pack['android_started'] and not pack['rpm_installed_on_live_system']
assert delivery['revision']==7 and delivery['negative_evidence_tests']==54
bundle=delivery['assembly']
assert bundle['board']==42 and bundle['kernel']==1 and bundle['hybris']==6 and bundle['packages']==49
assert bundle['policy_preparations']==bundle['policy_reverts']==6 and bundle['rejections_per_root']==16
assert bundle['headers']==798 and bundle['common']==797 and bundle['restored']==[795,754]
assert not bundle['transaction_scripts'] and bundle['legacy_warnings']==8 and bundle['other_warnings']==0
assert delivery['post']['audio']==11 and delivery['post']['stable_processes']==7 and not delivery['post']['health_started']
assert not any(delivery[k] for k in ['release_accepted','android_policy_active','real_boot','real_partition_rollback','rpm_install_on_production'])
assert {r['id'] for r in m['project'] if r['evidence'].endswith('init-delivery-20261219/RESULT.md')}==set()
confirmation=assembly['confirmation'];held=assembly['held_layout']
assert confirmation['boot']==held['source_boot']==m['boot']
assert confirmation['existing_service']['result']=='already-successful'
assert confirmation['condition_tests_on_staged_files']==10 and confirmation['checks_rejected']==44
assert confirmation['altered_log_cases']==32 and not confirmation['slot_utility_invoked']
assert not confirmation['automatic_confirmation_approved'] and not confirmation['physical_rollback']
assert confirmation['layout_interruptions']==held['exceptions_rolled_back']==34
assert held['late_conflict_refused'] and len(held['preflight_rejections'])==27 and not held['physical']
assert held['slot_service']==confirmation['unit_sha256']
files.extend([w/'confirmation-20261219/RESULT.md',here/'confirmation/README.md'])
trial=assembly['trial9_phone'];candidate=assembly['trial9_pair'];inverse=assembly['trial9_reverse']
profile=assembly['trial9_layout'];clean=assembly['trial9_install']
assert trial['boot']==candidate['source_boot']==m['boot'] and trial['audio']==11 and trial['stable_services']==7
assert trial['policy']==files9['rpm'] and trial['fixture_passes']==2 and trial['checks_per_run']==44
assert trial['rejected_per_run']==38 and trial['damaged_receipts_rejected']==22
assert trial['loader_verifications']==trial['transient_overlay_runs']==trial['raw_exec_denials']==4
assert trial['partition_minus_lvs_bytes']==2076672 and trial['read_from']==candidate['pair']['storage']=='boot_a'
assert candidate['changed_cpio']==['init'] and candidate['changed_tree_fields']==['/chosen/bootargs']
assert candidate['identical_builds']==2 and len(candidate['stale_pairs_rejected'])==6
assert candidate['unrelated_padding_bytes_preserved']==122 and inverse['byte_match'] and inverse['temp_removed']
for key in ('boot','fit'):
    assert inverse['old'][key]==early['boot_pair'][key]==trial['old_'+key]
    assert inverse['source_'+key]==candidate['pair'][key]==trial['trial_'+key]
assert clean['clean_rpms']==795 and clean['expected_headers']+1==files9['headers']==798
assert clean['header_file_rows']==44713 and not clean['additional_unit_overrides']
assert profile['inspected_root_files']==86 and profile['links_verified']==15 and profile['rejected']==17
assert profile['interruptions']==35 and profile['successful_restores']==2 and profile['mounts_from_fstab']==0
assert not any(trial[k] for k in ['reboot','flash','release_approved','production_activation','complete_system_root','physical_restore','real_ext4_mount'])
assert not any([clean['transaction_run'],profile['full_root'],candidate['boot_tool_run'],inverse['current_partition_restored']])
private9=assembly['trial9_rpm']
assert private9['boot']==m['boot'] and private9['headers_live']==795 and private9['headers_baseline']==753
assert private9['headers_trial']==clean['expected_headers']==797 and private9['rollback_headers']==753
assert private9['package_changes']==50 and private9['hybris_downgrades']==6 and private9['modules_counted']==1393
assert private9['reverted_entries']==783 and private9['negative_receipts']==36 and len(private9['executions'])==2
assert all(rec['stable_processes']==7 for rec in private9['executions']) and private9['scriptlets']=='disabled'
assert not any(private9[k] for k in ('production_changes','device_booted','release_accepted','installed_all_payloads','triggers'))
files.append(w/'paired-trial-20261219/INSTALL.md')
usb9=assembly['trial9_usb'];rt9=assembly['trial9_runtime']
assert usb9['trial']['fit_sha']==trial['trial_fit'] and usb9['independent_byte_match'] and usb9['unchanged_stage1']
assert usb9['original']['fit_sha']!=usb9['trial']['fit_sha'] and usb9['first_stage_reset_on_return']
assert usb9['stage2_offset']==4096 and usb9['transport_bytes']==33562624 and usb9['rejected']==17
assert not any(usb9[k] for k in ('phone_contact','trial_booted','ufs_loader_used','hardware_recovery_accepted','production_approved'))
assert rt9['boot']==trial['boot'] and rt9['android_pending']==files9['post']['pending'] and rt9['live_counts']['health_wait']==15
assert rt9['rejections']==84 and rt9['expected_mounts']==41 and rt9['requested_rpms']==13
assert rt9['live_graphics']['role']=='old' and rt9['live_graphics']['mapped']==9 and rt9['live_graphics']['platformcommon']!=rt9['candidate_platformcommon']
assert not any(rt9[k] for k in ('real_handoff','actual_trial_checked','live_candidate','live_android_ready','release_accepted'))
files.append(w/'paired-trial-20261219/RAM.md')
fresh9=assembly['empty9'];newfile=assembly['empty9_issues'];image9=assembly['empty9_ram']
assert fresh9['boot']==newfile['boot']==m['boot'] and fresh9['device_kernel']=='7.2.8'
assert fresh9['start_headers']==0 and fresh9['actual_rpm_headers_matched']==clean['clean_rpms']==795
assert fresh9['installed_headers']==clean['expected_headers']==797 and fresh9['imported_keys']==2
assert fresh9['triggers'] and fresh9['scriptlets'] and fresh9['dependency_check'] and len(fresh9['full_runs'])==2
assert fresh9['previous_key_header_difference']==1 and fresh9['installed_headers_sha']!=private9['installed_sha']
assert fresh9['android_roots']==3 and fresh9['android_matches']==217 and fresh9['policy_files']==41
assert fresh9['base_prechecks']==99 and fresh9['runtime_file_checks']==86 and fresh9['runtime_links']==15
assert fresh9['config_withdrawn'] and fresh9['temporary_cache_removed'] and fresh9['audio']==11
assert fresh9['rollback']['direct_downgrade_exit']==1 and fresh9['rollback']['restored_previous_headers']==796
assert fresh9['rollback']['returned_target_headers']==797 and fresh9['negative_receipts']==60
assert newfile['records']==40 and newfile['affected_paths']==39 and newfile['owned_kernel_modules']==1393
assert newfile['defaults_verified']==assembly['defaults']['expected_new_root'] and newfile['rpm_check_exit']==1
assert image9['readbacks']==2 and image9['prior_usb']==usb9['trial']['transport_sha'] and image9['exact_rollback']
assert image9['init']==fresh9['init_sha256'] and image9['early_modules']==19 and image9['first']==usb9['first_sha']
assert assembly['empty9_activation']['missing_or_wrong']==186 and assembly['empty9_layout']['refused']==40
assert not any(fresh9[k] for k in ('physical_rollback','host_rpmdb_import','rpm_verify_pass','real_lxc_init_started','release_accepted','boot_candidate_executed','device_candidate_installed'))
assert not (image9['production_ready'] or image9['device_trial'] or assembly['empty9_activation']['hardware_checked'])
assert any(r['line']=='116' and r['result']=='部分' and r['evidence'].endswith('empty-image-20261219/RESULT.md') for r in m['hadk'])
assert {r['id'] for r in m['project'] if r.get('previous_evidence',r['evidence']).endswith('empty-image-20261219/RESULT.md')}=={'BOOT-01','BOOT-03','RELEASE-01','RELEASE-03'}
files.extend([w/'empty-image-20261219/RESULT.md',here/'empty-image/README.md'])
files.extend([w/'paired-trial-20261219/RESULT.md',here/'trial/README.md'])
files.extend([w/'init-delivery-20261219/RESULT.md',here/'android-init/delivery/README.md'])
init=assembly['android_init']
android=assembly['android_health']
assert init['boot']==m['boot']==android['measured']['boot']
assert not init['changed_running_container'] and not init['automatic_boot_approved']
assert init['negative_cases']==41 and init['points_per_trial']==7 and len(init['private_mount_trials'])==2
assert init['after']['events']==12 and init['after']['interval_ms']['boot_request']==1002
assert not android['measured']['ready'] and android['negative_cases']==20 and android['measured']['boot_errors']==14
assert load(base/'boot-readiness-android.json')['android']==android['measured']
assert (base/'post-android-health.log').read_bytes()==(w/'android-init-20261219/android-watch-20261219-083445.log').read_bytes()
assert any(row['id']=='BOOT-01' and row['result']=='部分' and 'observed_evidence' in row for row in m['project'])
files.extend([w/'android-init-20261219/RESULT.md',here/'android-init/README.md'])
binder=assembly['binder_light']
files.extend([here.parent/'als/binder/README.md',w/'als-binder-20261219/RESULT.md'])
assert binder['boot']==m['boot'] and binder['handle']==51 and binder['android_type']==5
assert binder['hardware_events']==len(binder['observations'])==binder['live_socket_zero_frames']==10
assert binder['trace_points']==11 and binder['combined_policy_runs']==2 and binder['forwarded_qt_pairs']==6
assert binder['negative_cases']==90 and binder['trace_registrations_remaining']==0 and binder['audio_candidate']==11
assert not binder['full_service_activated'] and not binder['production_auto_brightness_accepted'] and not binder['hadk98']
assert any(row['line']=='98' and row['result']=='部分' and row.get('previous_evidence',row['evidence']).endswith('als-binder-20261219/RESULT.md') for row in m['hadk'])
lm=assembly['monitor_lifecycle']
assert lm['boot']==m['boot'] and lm['observed_signals']==22 and lm['negative_cases']==17 and not lm['induced_real_pressure']
assert not lm['production_activated'] and not lm['hadk39'] and not lm['hadk48']
adc=assembly['adc_channels']; transport=assembly['adc_transport']
assert transport['dt']==adc['candidate_board_sha256'] and not transport['activated'] and not adc['hardware_run']
assert adc['properties_appended']==40 and not adc['changed_original_properties'] and len(adc['input_map'])==8
files.extend([here/'monitor/lifecycle/README.md',w/'monitor-lifecycle-20261219/RESULT.md'])
usb=assembly['usb_type_c']
assert usb['boot']==m['boot'] and usb['production_mode']=='undefined' and not usb['activated']
assert usb['private_transaction_runs']==2 and usb['test_cases']==len(usb['outcomes'])==23 and usb['negative_checks']==15
assert usb['mobile_integration']['upgrade']==48 and usb['mobile_integration']['rolled_back']==795
assert not usb['physical_replug'] and not usb['hardware_accepted'] and usb['audio']==11
files.extend([here.parent/'mtp/power/README.md',w/'usb-supply-20261219/RESULT.md'])
assert assembly['charge']['boot']==m['boot'] and not assembly['charge']['hadk_131_accepted']
assert assembly['charge']['test_cases']=={'charge':3,'reject':7,'user':6}
assert assembly['charge']['current_usb']=='default/undefined' and assembly['charge']['earlier_usb']=='configured/charging_only'
files.extend([here/'charge/README.md',w/'charge-20261219/RESULT.md'])
assert assembly['assembly48']['new_set']==48 and assembly['assembly48']['boot']['boots']==2
assert assembly['assembly48']['header_count']==assembly['empty_root']['transactions']['stages']['installed']==796
assert assembly['empty_root']['transactions']['installs']['root3']['verify_deltas']==40
assert assembly['defaults']['boot']==m['boot'] and not assembly['defaults']['verified_clean']
assert sum(assembly['defaults']['categories'].values())==40 and assembly['defaults']['distinct_paths']==39
assert assembly['package_trust']['totals']['combined']['same_headers']==742
assert not any((assembly['assembly48']['release_accepted'],assembly['empty_root']['graphical_boot'],
                assembly['kernel_reproduction']['second_run']['usable'],assembly['wake_path']['physical_wake_proven'],
                assembly['trial_layout']['full_root_tested'],assembly['package_trust']['private_packages_signed']))
files.extend(w/(name+'-20261219')/'RESULT.md' for name in ('combined','standalone','clean-kernel','signatures'))
files.extend([here/name/'README.md' for name in ('standalone','signatures','combined')])
files.extend([here.parent/'plan.md',w/'clean-kernel-20261219/halt/RESULT.md'])
daily=load(w/'live-graphics-20261219/verified.json')
assert daily==plan['execution']['live_phone_20261219']==m['live_phone_20261219']
assert daily['headers']==798 and plan['current_baseline']['rpm_count']==800
assert daily['stock_irq_before']==16 and daily['alternate_irq']==0 and not daily['alternate_window_metadata_ok']
assert not daily['release_accepted'] and daily['audio']==11 and daily['rollback_isolated']==[798,798,797,796,796,795]
for record in m['hadk']+m['project']:
    if 'previous_evidence' in record:assert (base/record['previous_evidence']).is_file()
files.extend([w/'live-graphics-20261219/RESULT.md',here.parents[1]/'idle/README.md'])
light=load(w/'brightness-20261219/results.json')
assert light==m['brightness_20261219']==plan['execution']['brightness_20261219']
assert light['previous']==daily['digest'] and light['qt_channels_open_close']==8
assert light['measured_wake']['write_failures']==1 and light['measured_wake']['write_lead_us']==6783
assert light['qt_normal_path'] and not light['physical_nonzero_proven'] and not light['restarted_mce']
assert {r['id'] for r in m['project'] if 'prior_phone_report' in r}=={'DISPLAY-02','SENSOR-03','SENSOR-04','UX-03','POWER-05'}
assert {r['line'] for r in m['hadk'] if 'prior_phone_report' in r}=={'98','122'}
for r in m['project']+m['hadk']:
    if 'prior_phone_report' in r:assert (base/r['prior_phone_report']).is_file()
files.extend([w/'brightness-20261219/RESULT.md',here.parents[1]/'light/README.md'])
watch=load(w/'supervision-20261219/result.json')
assert watch==plan['execution']['supervision_20261219']==m['supervision_20261219']
assert watch['current']==plan['execution']['iteration_20261220']['backlight']['prior']
assert watch['headers']==799 and watch['old_headers']==light['rpm_headers']==798
assert watch['isolated_undo']==2 and watch['lifecycle_per_pass']==9 and watch['source_mismatches']==15
assert watch['active']==0 and not watch['energy_proven'] and not watch['production_rollback']
files.extend([w/'supervision-20261219/RESULT.md',here.parents[1]/'supervision/README.md'])
from runpy import run_path
stage2_dir=here/'android-init/second-stage'
stage2_folder=w/'halium-loops-20261219'
latest=run_path(str(stage2_dir/'index10.py'))['collect'](stage2_folder)
assert latest==m['init_20261220']==plan['execution']['init_20261220']
assert latest['capture']['current_headers']==watch['headers']
assert latest['capture']['isolated_init'] and not latest['capture']['production']['ready']
assert latest['capture']['fresh_packages']==795 and latest['capture']['read_only_mounts']==42
assert latest['capture']['first_boot_jobs']==9 and not latest['hardware_accepted']
assert m['kernel_area']==m['areas'][0]['area']=='内核、固件与启动'
assert len(m['hardware_domains'])==len(set(m['hardware_domains']))==18
assert [r['area'] for r in m['areas'][1:]]==m['hardware_domains']
assert {row['id'] for row in m['project'] if 'stage2_evidence' in row}=={'BOOT-01','BOOT-03','GNSS-01','POWER-01','UX-04','UX-07','USB-01','RELEASE-01','RELEASE-03'}
assert {row['line'] for row in m['hadk'] if 'stage2_evidence' in row}=={'116','122'}
for row in m['project']+m['hadk']:
    if 'stage2_evidence' in row:
        assert (base/row['stage2_evidence']).is_file() and row['result']!='通过'
files.extend([stage2_dir/'README.md',stage2_folder/'RESULT.md',stage2_folder/'distribution.md',stage2_folder/'DONOR.md'])
iteration=run_path(str(here/'dec20.py'))
current=iteration['snapshot'](w)
assert current==m['iteration_20261220']==plan['execution']['iteration_20261220']
screen=current['backlight']
assert screen['current']==plan['current_baseline']['current_rpm_fingerprint']
assert screen['unchanged_processes']==15 and screen['isolated_panel_on']==4 and screen['pending_conditions']==9
assert not screen['active'] and not screen['real_wake_tested'] and not screen['system_rollback_executed']
assert current['adreno']['submissions']==current['adreno']['ahb_events']==12
assert current['adreno']['dt']['old_properties_preserved']==4570 and not current['adreno']['dt']['booted']
idle=current['idle']
assert idle['observed']['empty']==1459 and idle['observed']['rounds']==idle['replayed_rounds']==1479
assert not idle['observed']['energy_measured'] and not idle['installed']
assert current['combined']['tree']['paths']==37236 and current['boot_subset']['entries']==184
assert current['boot_subset']['fsck_runs']==3 and not current['boot_subset']['physical_rollback']
assert {r['line'] for r in m['hadk'] if 'dec20_evidence' in r}==iteration['HADK'].keys()
assert {r['id'] for r in m['project'] if 'dec20_evidence' in r}==iteration['CHANGES'].keys()
for row in m['project']+m['hadk']:
    if 'dec20_evidence' in row:
        assert (base/row['dec20_evidence']).is_file()
        assert (row['result']=='通过')==(row.get('id')=='BT-01')
bt=current['bluetooth']
assert bt['discovery_passed'] and bt['negative_checks']==51 and bt['rfkill_soft']==1
assert not bt['pairing_verified'] and not bt['obex_verified'] and not bt['audio_tested']
assert all(x['witnessed_seconds']>=5 and x['rssi_windows']==10 for x in bt['tests'][1:])
wg=current['vpn']
assert wg['negative_checks']==75 and wg['original_manager_exit']==134 and wg['dns_native_candidate']==448
assert wg['disconnected_glib_issue'] and not wg['dns_source']['full_rebuild'] and not wg['remote_vpn_tested']
assert [x['dual_stack'] for x in wg['tests']]==[False,True,True]
assert [x['rollback_headers'] for x in wg['tests']]==[None,800,800]
assert all(x['modules_restored']==13 and x['host_network_unchanged'] for x in wg['tests'])
for k,verdict in [('BT-01','verified-current'),('WIFI-04','partial')]:
    assert next(r['status'] for r in plan['features'] if r['id']==k)==verdict
files.extend(w/rel for rel,_,kind in iteration['LABELS'].values() if kind=='report')
files.extend([here.parents[1]/f/'README.md' for f in ('adreno','light/current','idle/current','bluetooth','bluetooth/discovery','wifi-control/tunnel')])
files.append(stage2_dir/'root/README.md')
observed=run_path(str(here/'boot-recheck/observed.py'))
latest=observed['snapshot'](w)
assert latest==m['observed_20261220']==plan['execution']['observed_20261220']
current=plan['current_baseline']
assert current['current_boot_id']==m['current_boot']==latest['ordinary_boot']['boot']
assert m['integration_source_boot']==m['boot']==latest['ordinary_boot']['previous']!=m['current_boot']
assert current['camera_hal_running']==15 and not current['rc1_pending'] and not current['original_lipstick_mapping']
assert current['pending_service_watchers']==0 and current['pinyin_compat_installed']==2
assert not latest['ordinary_boot']['release_accepted'] and not latest['keyboard']['production_install']
assert {r['id'] for r in m['project'] if 'observed_evidence' in r}==observed['PROJECT'].keys()
assert {r['line'] for r in m['hadk'] if 'observed_evidence' in r}==observed['HADK'].keys()
for row in m['hadk']+m['project']:
    if 'observed_evidence' in row:
        assert (base/row['observed_evidence']).is_file()
        assert row['result']==('通过' if row.get('line')=='39' else '异常' if row.get('line')=='122' else '部分')
for row in plan['features']:
    if row['id'] in observed['PROJECT']:
        assert row['status']==observed['PROJECT'][row['id']][0]
assert (base/'field-notes.md').read_text().strip() in (base/'MATRIX.md').read_text()
files.extend(w/rel for rel,_,kind in observed['LABELS'].values() if kind=='report')
files.extend([here/'boot-recheck/README.md',here.parents[1]/'pinyin-compat/keyboards/README.md'])
total=0
for p in files:
    for link in re.findall(r'\]\(([^\n)]+)\)',p.read_text()):
        if link.startswith(('http://','https://','#')):continue
        target=p.parent/link.split('#')[0]
        assert target.exists(),target
        total+=1
print(f'coverage=verified|hadk=25|project=80|domains=18|kernel=1|hardware_domains=18|hardware_guide=19|local_references={total}')
