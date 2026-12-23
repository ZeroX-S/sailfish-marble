#!/usr/bin/env python3
"""Restore only the five original V9 Pinyin paths, from its exact source commit."""
import argparse
import hashlib
import json
import os
import subprocess
from pathlib import Path

p=argparse.ArgumentParser();p.add_argument('v9_repo',type=Path);p.add_argument('output',type=Path);a=p.parse_args()
revision='80086bd6b2b9b33a2e7bda271b57d6e05ab92ffe'
assert not a.output.exists()
base='usr/share/maliit/plugins/com/jolla'
files=[base+'/handlers/MarblePinyinInputHandler.qml',base+'/handlers/MarblePinyinPredictor.qml',base+'/layouts/marble_zh_cn_pinyin.conf']
links={base+'/handlers/Xt9CpInputHandler.qml':'MarblePinyinInputHandler.qml',base+'/layouts/marble_zh_cn_pinyin.qml':'zh_cn_pinyin.qml'}
lock=[]
for name in files:
    source='device/packaging/assets/droid-config-marble/'+name
    data=subprocess.check_output(['git','-C',str(a.v9_repo),'show',revision+':'+source])
    assert data.startswith(b'// SPDX-License-Identifier: MIT') or name.endswith('.conf')
    target=a.output/name;target.parent.mkdir(parents=True,exist_ok=True);target.write_bytes(data);target.chmod(0o644)
    lock.append({'path':name,'source_path':source,'source_commit':revision,'sha256':hashlib.sha256(data).hexdigest(),'mode':'0644'})
for name,destination in links.items():
    target=a.output/name;target.parent.mkdir(parents=True,exist_ok=True);os.symlink(destination,target)
    lock.append({'path':name,'symlink':destination})
assert len(lock)==5
assert b'KeypadPredictor' in (a.output/files[1]).read_bytes()
(a.output.parent/'source-lock.json').write_text(json.dumps({'source_revision':revision,'paths':lock,'dconf_changes':False,'mce_changes':False,'keyboard_service_restart':False},indent=2)+'\n')
print('pinyin_compat_payload=ready|regular_files=3|relative_symlinks=2|source=exact-v9|user_layout_changes=0')
