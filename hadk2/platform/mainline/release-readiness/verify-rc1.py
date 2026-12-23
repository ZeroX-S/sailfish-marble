"""Reconcile one immutable RC1 capture. Passing this script is not release acceptance."""
import hashlib,json,re,sys,tarfile
from pathlib import Path

here=Path(__file__).resolve().parent
pin="717ffe79-92d6-44ea-80ed-e52a7fd3abc7"

def digest(p):
    return hashlib.sha256(p.read_bytes()).hexdigest()

def verify(root):
    def read(name):return (root/name).read_text()
    def phone(name,probe=False):
        data=read(name)
        assert 'boot='+pin in data, name
        if probe:assert 'phone_probe_exit=0|' in data,name
        return data
    final=phone('system/final-state.log')
    assert '/sys/module/qcom_iris/parameters/hfi_dump=N' in final
    assert 'remaining_staging_dirs=0' in final and 'system_failed=0' in final
    assert '/sys/module/qcom_iris/refcnt=0' in final and '/power/runtime_status=suspended' in final
    assert 'primary_crc32=pass|backup_crc32=pass' in final
    assert (root/'kernel/release.ko').read_bytes()==(root/'kernel/control-r56.ko').read_bytes()
    assert digest(root/'kernel/control-r56.ko')=='41c53ee422c541b423148aed0b1e0fae61a259b400ca0c9f3f539949220d311e'
    assert digest(root/'kernel/candidate-r56.ko')=='2a34fe7d69fef44b0d4eb2185dfbd02dd4f055a0283de441c99301ff69d5204c'
    for k in ('current','next-start','probe-preserved-audio11','probe-running-camera','final','policy'):
        latest=phone('close/'+k+'.log')
        if k=='current':
            assert 'system_failed=0' in latest and 'remaining_staging_dirs=0' in latest
            assert '/sys/module/qcom_iris/parameters/hfi_dump=N' in latest
        if k=='next-start':assert latest.count('state=pending')==3 and 'unmet=6' in latest
        if k=='probe-preserved-audio11':assert 'audio11=preserved' in latest
        if k=='probe-running-camera':assert 'camera_runtime=activation_pending' in latest
        if k=='final':assert 'unexpected_restarts=0' in latest and 'remaining_temp=0' in latest
        if k=='policy':assert 'autosuspend_policy=v i 1' in latest
    receipt=phone('system/installed-current.log')
    state=phone('system/rc1-final.log')
    assert 'system_failed=0' in state and 'slot=a|' in state and 'successful=1|unbootable=0|primary_crc32=pass|backup_crc32=pass' in state
    assert re.findall(r'^/sys/fs/ext4/[^/]+/errors_count=(\d+)$',state,re.M)==['0']*6
    assert 'rpm_count=795' in state and 'rpm_names=794' in state
    assert 'iris_state=suspended|refs=0' in receipt
    assert 'rc1_packages=7|upstream_owners=8|verify=pass|remove_simulation=pass' in receipt
    assert 'features=22' in receipt
    assert re.findall(r'^module=([^|]+)\|state=pending',receipt,re.M)==['mce','dsme-server','sensorfwd']
    assert 'memory=s "unknown"' in receipt and receipt.count('temperature=i -9999')==3
    assert 'activation_probe=complete|unmet=6' in receipt
    assert 'camera_runtime=activation_pending' in phone('system/current-camera.log')
    assert 'running=6bae2a01667f0e681574eb4fe03825ba2646c7cab714f5dfae9d88180aae4a11' in phone('system/current-camera.log')
    for log in ('post-inventory-audio','post-rc1-audio','audio-after-als','after-r2-audio','rc1-final-audio'):
        a=phone('system/'+log+'.log')
        assert a.count('.ko: OK')==6 and 'audio11=preserved|top_legacy=Y|tdm_endpoint=2|pulse=14539|lipstick=14607' in a
    hashes={n:h for h,n in (l.split() for l in (here/'rc1-rpms.sha256').read_text().splitlines())}
    assert len(hashes)==7 and all(n[:-4]+'\n' in receipt for n in hashes)
    h,name=read('bundle.sha256').split()
    assert digest(root/name)==h
    with tarfile.open(root/name) as arc:
        assert len(arc.getmembers())==8
        assert set(arc.getnames())==set(hashes)|{'rc1-rpms.sha256'}
        assert arc.extractfile('rc1-rpms.sha256').read()==(here/'rc1-rpms.sha256').read_bytes()
        for n,v in hashes.items():assert hashlib.sha256(arc.extractfile(n).read()).hexdigest()==v
    tx=phone('system/combined-replay.log',True)
    assert tx.count('|rpms=7|paths=14|contents=match|erase=clean|scope=payload-no-scripts')==2
    assert 'combined_bundle=pass' in tx
    assert 'installed=2|features=22|keymap=same' in phone('ssu/install.log',True)
    assert 'installed=3|rpm_erase_test=pass|services_restarted=0' in phone('system/install.log',True)
    assert 'als_installed=1|original_unchanged=1|activation=pending' in phone('als/install.log',True)
    assert 'iris_upgrade=pass|installed=2|replaced=1' in phone('video/r2/install.log',True)
    assert 'hfi_unsupported=' in phone('video/hfi-installed.log')
    cls=json.loads(read('kernel/replay.json'))
    assert cls['device_test_of_patch'] is False and cls['predicted_removed']==8 and cls['predicted_kept']==107
    assert 'trace_reset=N' in phone('video/requests.log')
    direct=phone('video/first.log',True)
    assert direct.count('marble_iris_decode=ready|input=H264|capture=NV12|frames=8|checkerboard_phases=4,4')==2
    assert 'marble_iris_encoder=ready|format=H264|frames=8' in direct and 'iris_cleanup=0' in direct
    assert re.findall(r'^marble_iris_encoded_frame\|number=(\d+)',direct,re.M)==list('01234567')
    assert 'mp4_finished=failed|mode=playbin|full=48|seek=0' in phone('video/installed-mp4a.log')
    summary={}
    stages=[(0,48,'eos'),(24,6,'seek'),(12,7,'seek'),(36,12,'eos'),(0,48,'eos')]
    sequence=[n for first,count,status in stages for n in range(first,first+count)]
    for tag in ('installed','controls'):
        video=phone('video/'+tag+'-r2.log',True)
        assert 'gst_cleanup=0' in video
        groups=video.split('start_mode=')[1:]
        assert len(groups)==2
        hw=tag=='installed'
        sample=[]
        for i,part in enumerate(groups):
            decoder='v4l2h264dec' if hw else 'avdec_h264'
            label='playbin'+('3' if i else '')
            assert 'chosen_decoder='+decoder+'\n' in part
            assert 'pause_resume=1|' in part
            assert f'mp4_finished=pass|mode={label}|full=48|seek=73' in part
            for j,(first,count,result) in enumerate(stages):
                assert f'video_pass={j}|start={first}|frames={count}|result={result}' in part
            frames=re.findall(r'^gst_frame=(\d+)\|format=(\w+)\|luma=(\d+),(\d+),(\d+),(\d+)$',part,re.M)
            assert [int(f[0]) for f in frames]==sequence
            for num,fmt,*luma in frames:
                assert fmt==('NV12' if hw else 'I420')
                assert all((int(y)>165 if (int(num)%2)^(j in (1,2)) else int(y)<75) for j,y in enumerate(luma))
            irq=int(re.search(r'result_mode=multiseek3?\|rc=0\|irq_delta=(\d+)',part)[1])
            assert (irq>0)==hw
            sample.append(dict(mode=label,frames=len(frames),irq=irq,decoder=decoder))
        qt=phone('video/qt-'+tag+'-r2.log',True)
        assert 'gst_cleanup=0' in qt and 'qt_backend=1|' in qt
        assert 'qt_end=1|good=48|bad=0|repeat=1|without_time=0|audio_track=0|error=0' in qt
        irq=int(re.search(r'result_mode=qt\|rc=0\|irq_delta=(\d+)',qt)[1])
        assert (irq>0)==hw
        summary[tag]=dict(streams=sample,qt_frames=48,qt_irq=irq)
    cache=phone('video/cache-r2.log',True)
    assert cache.count('application_profile=/etc/sailjail/permissions/jolla-gallery.profile')==2
    assert cache.count('qt_end=1|good=48|bad=0|')==4 and 'gst_cleanup=0' in cache
    seq=re.findall(r'attribution=(\w+)\|mode=qt\|irqs=(\d+)',cache)
    assert [x for x,n in seq]==['stock','scoped']*2 and all((int(n)>0)==(x=='scoped') for x,n in seq)
    replay=read('sdk/replay.log')
    assert re.findall('^passed=(.+)$',replay,re.M)==['base','memory','thermal','integrated','late','corrupt','no-cpu','duplicate','missing','shutdown']
    assert re.findall(r'^mce_level=(\w+)\|',replay.split('begin=memory')[1].split('passed=memory')[0],re.M)==['warning','critical','warning','unknown','normal']
    assert 'dsme_delayed_battery=(24,)' in replay
    sdk=phone('sdk/live-candidate.log',True)
    assert 'memory_unit_cases=42' in sdk and 'temporary_psi_triggers=2' in sdk and 'trigger_cleanup=pass' in sdk and sdk.count('cpu_zones=13')==3
    raw=phone('als/ssc-raw.log',True)
    assert 'name=tcs3701' in raw and 'first_lux=0.000' in raw and 'closed=1' in raw
    assert 'screen_on_window=unavailable' in phone('als/cross1.log',True)
    return dict(boot=pin,packages=hashes,artifact=h,audio=11,ssu=22,video=summary,registry_ab=seq,
                not_active=['mce-memory','dsme-temperature','sensorfw-als','camera-hal-15'],
                end_to_end_gallery=False,boot_image_changed=False,release_accepted=False)

if __name__=='__main__':
    if not __debug__: sys.exit('Run without -O')
    print(json.dumps(verify(Path(sys.argv[1])),indent=2))
