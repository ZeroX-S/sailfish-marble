#!/usr/bin/env python3
"""Run the exact GPT commit body on sparse regular-file fixtures."""
import argparse
import importlib.util
import json
import os
from pathlib import Path
import shlex
import subprocess
import tempfile

p=argparse.ArgumentParser(description=__doc__);p.add_argument('capture',type=Path);p.add_argument('plan',type=Path);p.add_argument('script',type=Path);a=p.parse_args()
g=json.loads((a.capture/'geometry.json').read_text());proposal=json.loads((a.plan/'plan.json').read_text())
before=[(a.capture/n).read_bytes() for n in ['primary.bin','backup.bin']]
after=[(a.plan/n).read_bytes() for n in ['primary-after.bin','backup-after.bin']]
body=a.script.read_text();body=body[body.index('primary_hash()'):]
offsets=[g['primary_start_lba']*4096,g['backup_start_lba']*4096]
groups=0
for case in ['normal','wrong-primary','unknown-backup','backup-only','already-done','unexpected-primary-first']:
 with tempfile.TemporaryDirectory(prefix='marble-gpt-commit-test-') as temp:
  r=Path(temp);disk=r/'disk';bundle=r/'bundle';bundle.mkdir();state=r/'state';state.mkdir()
  for name,data in zip(['primary-after.bin','backup-after.bin'],after):(bundle/name).write_bytes(data)
  initial=list(before)
  if case=='wrong-primary':x=bytearray(initial[0]);x[16]^=1;initial[0]=bytes(x)
  if case=='unknown-backup':x=bytearray(initial[1]);x[-4096+16]^=1;initial[1]=bytes(x)
  if case=='backup-only':initial[1]=after[1]
  if case=='already-done':initial=list(after)
  if case=='unexpected-primary-first':initial[0]=after[0]
  fd=os.open(disk,os.O_RDWR|os.O_CREAT,0o600);os.ftruncate(fd,g['disk_bytes'])
  for pos,data in zip(offsets,initial):os.pwrite(fd,data,pos)
  sentinel_positions=[0,0x20106*4096,(g['backup_start_lba']-1)*4096]
  for pos in sentinel_positions:os.pwrite(fd,b'\xa5'*4096,pos)
  os.close(fd)
  script=r/'commit.sh';writes=r/'writes'
  prelude=f'''#!/bin/sh
set -eu
set -o pipefail
bundle={shlex.quote(str(bundle))}
state={shlex.quote(str(state))}
bb() {{
 if [ "$1" = blockdev ];then [ "$2" = --flushbufs ];return;fi
 if [ "$1" = dd ];then
  for arg do case "$arg" in of=*) printf '%s\\n' "$arg" >> {shlex.quote(str(writes))} ;;esac;done
 fi
 /usr/bin/busybox "$@"
}}
'''
  script.write_text(prelude+body.replace('/dev/sde',shlex.quote(str(disk))))
  x=subprocess.run(['/usr/bin/busybox','sh',str(script)],capture_output=True,text=True)
  success=case in ['normal','backup-only','already-done'];assert (x.returncode==0)==success,(case,x.stdout,x.stderr)
  with disk.open('rb') as stream:
   actual=[]
   for pos,data in zip(offsets,initial):stream.seek(pos);actual.append(stream.read(len(data)))
   for pos in sentinel_positions:stream.seek(pos);assert stream.read(4096)==b'\xa5'*4096
  assert actual==(after if success else initial)
  count=len(writes.read_text().splitlines()) if writes.exists() else 0
  assert count==({'normal':2,'backup-only':1}.get(case,0)),(case,count)
  if case=='normal':assert x.stdout.index('write-backup')<x.stdout.index('write-primary')
  groups+=1
print(f'gpt_commit_test=ready|groups={groups}|real_dd=yes|compare_before_write=covered|backup_resume=covered|repeat_write=blocked|payload_sentinels=unchanged|phone_writes=0')
