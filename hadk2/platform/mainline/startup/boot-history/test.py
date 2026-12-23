#!/usr/bin/env python3
"""Run the shell collector with isolated files and systemd/kernel stand-ins."""
from pathlib import Path
import os, stat, subprocess as sp, tempfile, uuid
src=Path(__file__).resolve().parent
with tempfile.TemporaryDirectory() as root:
    w=Path(root)
    state=w/'state';state.mkdir(mode=0o700)
    boot=w/'boot';report=w/'feedback'
    stubs=w/'stubs';stubs.mkdir()
    def stub(name,cmd):
        target=stubs/name
        target.write_text('#!/bin/sh\nset -eu\n'+cmd+'\n')
        target.chmod(0o755)
    stub('id','echo 0')
    stub('stat','if [ "$2" = "%u:%g:%a" ];then echo 0:0:700;else wc -c < "$3";fi')
    stub('uname','echo 7.2.8')
    stub('bb','[ "$1" = timeout ] && [ "$5" = systemctl ] && [ "$6" = show ] || exit 2;echo ActiveState=active;echo Result=success;echo Secret=foo')
    stub('dmesg',"""echo '[    3.425002] boot_kpi: M - DRIVER GPU Ready'
echo '[    3.452747] kgsl-3d 3d00000.gpu: Runtime PM usage count underflow!'
echo '[    3.454028] marble_hwc2_prepare=blocked|reason=kgsl-prepare'
echo '[    9.039412] marble_hwc2_prepare=ready|boot_id=omitted'
echo '[   46.889003] kgsl kgsl-3d0: CP: AHB bus error, private-value'
echo 'sensitive-string'""")
    text=(src/'collect.sh').read_text()
    for a,b in [('/var/lib/marble-boot-history',state),('/run/marble-boot-feedback-result',report),
               ('/proc/sys/kernel/random/boot_id',boot),('/usr/libexec/marble-official/busybox',stubs/'bb'),
               ('/run/marble-hardware',boot),('PATH=/usr/sbin','PATH='+str(stubs)+':/usr/sbin')]:
        assert text.count(a)==1,a
        text=text.replace(a,str(b))
    script=w/'run.sh';script.write_text(text)
    counter=0
    def change_boot():
        b=str(uuid.uuid4())
        boot.write_text(b+'\n')
        return b
    def run(ok=True):
        global counter
        ret=sp.run(['sh',script],text=True,capture_output=True,timeout=8)
        assert (ret.returncode==0)==ok,ret
        assert not list(state.glob('.snapshot.*'))
        counter+=1
        if not ok:return
        rows=sorted(state.glob('????????-*.state')); assert 1<=len(rows)<=8
        f=rows[-1]
        assert stat.S_IMODE(f.stat().st_mode)==0o600
        data=f.read_text()
        assert boot.read_text().strip() in data and 'sensitive-string' not in data and 'private-value' not in data and 'Secret' not in data
        assert 'graphics_failure_s=3.454028' in data and 'graphics_ready_s=9.039412' in data and 'kgsl_pm_underflow=1' in data and 'kgsl_ahb=1' in data
        assert 'display.ActiveState=active' in data
        return data
    def good(b):
        return f'''format=marble-boot-feedback-v3
boot_id={b}
status=handoff-complete
reason=
initial_verified=1
mce_initial_ready=1
visible_samples=82
lit_samples=82
stage_mask=31
own_framebuffer=104
handoff_framebuffer=108
master_held=0
resources_released=1
started_ms=3413
ready_ms=3435
finished_ms=50023
mce_attempts=1
'''
    b=change_boot()
    assert 'report=missing' in run()
    for invalid in [good(str(uuid.uuid4())), good(b)+'status=stopped\n',good(b).replace('stage_mask=31','stage_mask=31a'),
            good(b).replace('resources_released=1','resources_released=0'),good(b).replace('lit_samples=82','lit_samples=83'),
            good(b)+'unexpected=oops\n',good(b).replace('reason=','reason=/bad/file'),good(b)[:100],good(b).replace('handoff-complete','not-known')]:
        report.write_text(invalid)
        assert 'report=invalid' in run()
    report.write_text(good(b).replace('handoff-complete','running'))
    assert 'status=running' in run()
    report.write_text(good(b))
    final=run()
    assert 'report=valid' in final and 'status=handoff-complete' in final
    report.unlink()
    assert run()==final
    assert len(list(state.glob('*.state')))==1
    (state/'unrelated').write_text('keep')
    expected=[]
    for i in range(12):
        b=change_boot();expected.append(b)
        report.write_text(good(b).replace('handoff-complete','startup-error').replace('reason=','reason=display.service'))
        assert 'status=startup-error' in run()
    assert [f.name[9:-6] for f in sorted(state.glob('*.state'))]==expected[-8:]
    assert (state/'unrelated').read_text()=='keep'
    boot.write_text('invalid');run(False)
    print('boot_history=pass|cases=%d|retained=8|actual_services_accessed=0'%counter)
