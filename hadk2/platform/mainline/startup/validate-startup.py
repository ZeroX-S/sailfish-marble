#!/usr/bin/env python3
"""Exercise actual startup gates in a private Linux mount namespace.

Only external hardware/container dependencies and absolute fixture paths are
substituted. Config binding and inode checks use real bind mounts. No phone,
Android container, renderer or sound device is opened.
"""
import argparse
import hashlib
import os
from pathlib import Path
import shlex
import subprocess
import tempfile

p=argparse.ArgumentParser(description=__doc__)
p.add_argument('baseline_session',type=Path)
a=p.parse_args();here=Path(__file__).resolve().parent
assert os.geteuid()==0
def write(path,text):path.write_text(text);path.chmod(0o755)
with tempfile.TemporaryDirectory(prefix='marble-startup-test-') as temp:
    r=Path(temp);bin=r/'bin';bin.mkdir();config=r/'android.conf';config.write_text('fixture config\n')
    stage=r/'stage';boot=r/'boot-id';boot.write_text('fixture-boot\n');(r/'hardware').touch()
    (r/'state').write_text('STOPPED\n');(r/'mode').write_text('normal\n');(r/'calls').write_text('0\n')
    env=os.environ.copy();env['PATH']=str(bin)+':/usr/sbin:/usr/bin:/sbin:/bin'
    write(bin/'uname','#!/bin/sh\nprintf "7.2.8\\n"\n')
    write(bin/'assert-lv','#!/bin/sh\nexit 0\n')
    write(bin/'lxc-info',f'''#!/bin/sh
case " $* " in
 *" -pH "*) [ "$(cat {r}/mode)" != changed ] && echo 123 || echo 124 ;;
 *) cat {r}/state ;;
esac
''')
    prepare=r/'upstream-prepare'
    upstream=f'''#!/bin/sh
set -eu
case "$1" in
 start)
  n=$(cat {r}/calls);echo $((n+1)) > {r}/calls
  mode=$(cat {r}/mode)
  [ "$mode" != fail ] || exit 7
  mkdir {stage}
  cp {boot} {stage}/boot-id
  cp {config} {stage}/android.conf
  touch {stage}/config-bound
  [ "$mode" = unbound ] || mount --bind {stage}/android.conf {config}
  ;;
 stop)
  if mountpoint -q {config};then umount {config};fi
  rm -rf {stage}
  ;;
esac
'''
    write(prepare,upstream)
    script=(here/'prepare-graphics.sh').read_text()
    replacements={
      '/usr/libexec/marble-official/busybox':'/usr/bin/busybox',
      '/usr/libexec/marble-official/marble-halium-hwc2/prepare-sidecar-hwc2-lxc.sh':str(prepare),
      '/usr/libexec/marble-official/assert-lv':str(bin/'assert-lv'),
      '/run/marble-hwc2-prepare':str(stage),'/usr/share/marble-halium/android.conf':str(config),
      '/proc/sys/kernel/random/boot_id':str(boot),'/run/marble-hardware':str(r/'hardware'),
      'PATH=/usr/sbin:/usr/bin:/sbin:/bin':'PATH='+env['PATH'],
      '479def43865ac1788404c7f76720f4644182c6f5dc86b70b9a7067845e8b58eb':hashlib.sha256(prepare.read_bytes()).hexdigest()}
    for old,new in replacements.items():assert old in script;script=script.replace(old,new)
    helper=r/'prepare-test.sh';write(helper,script)
    groups=0
    def run(mode,success=True):
        x=subprocess.run(['sh',str(helper),mode],env=env,capture_output=True,text=True)
        assert (x.returncode==0)==success,(mode,x.stdout,x.stderr)
        return x.stdout+x.stderr
    try:
        assert 'source=start-pre' in run('start');assert (r/'calls').read_text().strip()=='1';groups+=1
        assert 'source=existing' in run('start');assert (r/'calls').read_text().strip()=='1';run('verify');groups+=1
        (stage/'boot-id').write_text('stale-boot\n');run('verify',False);run('start',False);groups+=1
        (stage/'boot-id').write_text(boot.read_text());(r/'state').write_text('RUNNING\n');run('stop',False)
        assert subprocess.run(['mountpoint','-q',str(config)]).returncode==0;groups+=1
        (r/'state').write_text('STOPPED\n');run('stop');assert not stage.exists();groups+=1
        (r/'mode').write_text('fail\n');run('start',False);assert not stage.exists();groups+=1
        (r/'mode').write_text('unbound\n');assert 'preparation-not-published' in run('start',False);run('verify',False);run('stop');groups+=1
        prepare.write_text(upstream+'\n# changed input\n');assert 'preparation-source' in run('start',False);groups+=1
        write(prepare,upstream)
        (r/'state').write_text('RUNNING\n');run('start',False);assert not stage.exists();groups+=1
    finally:
        if subprocess.run(['mountpoint','-q',str(config)]).returncode==0:subprocess.run(['umount',str(config)],check=True)
    # Compile the exact generated memfd block into a tiny caller with the same
    # fail behavior. Other graphics probes remain byte-preserved by the patcher.
    session=r/'session.sh'
    subprocess.run(['python3',str(here/'patch-session.py'),str(a.baseline_session),str(session)],check=True)
    text=session.read_text();start=text.index('# The Android start barrier');end=text.index('\nfor service in vendor.',start)
    block=text[start:end].replace('/usr/libexec/marble-startup/prepare-graphics.sh',str(bin/'verify')).replace('/proc/uptime',str(r/'uptime'))
    write(bin/'verify',f'#!/bin/sh\n[ "$(cat {r}/proof)" = ready ]\n')
    write(bin/'sleep',f'''#!/bin/sh
read n _ < {r}/uptime
n=${{n%%.*}}
printf '%s.00 0.00\\n' "$((n+4))" > {r}/uptime
''')
    write(bin/'lxc-attach',f'''#!/bin/sh
set -eu
mode=$(cat {r}/mode)
case " $* " in
 *" /system/bin/getprop "*)
  n=$(cat {r}/gets);n=$((n+1));echo "$n" > {r}/gets
  [ "$mode" != rpcfail ] || exit 1
  if [ "$mode" = already ] || {{ [ "$mode" = delayed ] && [ "$n" -ge 3 ]; }} || [ -f {r}/setdone ];then echo true;else echo false;fi
  ;;
 *" /system/bin/setprop "*)
  [ "$mode" != rpcfail ] || exit 1
  [ "$mode" != set ] || touch {r}/setdone
  ;;
 *) exit 99 ;;
esac
''')
    caller=r/'memfd-test.sh'
    write(caller,'#!/bin/sh\nset -eu\n'+f'export PATH={env["PATH"]}\nbb=/usr/bin/busybox\nandroid_pid=123\nboot=fixture-boot\n'+
          'fail() { printf "blocked=%s\\n" "$1";exit 1; }\n'+block+'\nprintf "render_gate=reached\\n"\n')
    memfd_groups=0
    for mode,success,reason in [('already',True,''),('set',True,''),('delayed',True,''),
                               ('never',False,'readiness-timeout'),('rpcfail',False,'readiness-timeout'),
                               ('changed',False,'session-changed'),('no-proof',False,'graphics-preparation')]:
        (r/'mode').write_text(mode+'\n');(r/'proof').write_text('absent\n' if mode=='no-proof' else 'ready\n')
        (r/'gets').write_text('0\n');(r/'uptime').write_text('0.00 0.00\n');(r/'setdone').unlink(missing_ok=True)
        x=subprocess.run(['sh',str(caller)],env=env,capture_output=True,text=True,timeout=5)
        assert (x.returncode==0)==success,(mode,x.stdout,x.stderr)
        if success:assert 'render_gate=reached' in x.stdout and 'marble_hwc2_memfd=ready' in x.stdout
        else:assert reason in x.stdout and 'render_gate=reached' not in x.stdout
        if mode=='delayed':assert 'attempts=2' in x.stdout
        if mode in ['changed','no-proof']:assert (r/'gets').read_text().strip()=='0'
        memfd_groups+=1
    print(f'startup_readiness_test=ready|barrier_groups={groups}|memfd_groups={memfd_groups}|bind_checks=real|stale_proof=blocked|rpc_failure=bounded|changed_session=blocked|sound_devices=0')
