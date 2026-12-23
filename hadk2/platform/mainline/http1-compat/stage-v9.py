#!/usr/bin/env python3
import argparse
import hashlib
import json
import os
import subprocess
from pathlib import Path

p=argparse.ArgumentParser();p.add_argument('v9_repo',type=Path);p.add_argument('output',type=Path);a=p.parse_args()
revision='80086bd6b2b9b33a2e7bda271b57d6e05ab92ffe'
expected={
 'etc/profile.d/90-marble-soup.sh':'8ef106a5aa6a4b5bafbee0c519440d96cb4dd78167cd994dafe2d91be3de9196',
 'var/lib/environment/nemo/90-marble-soup.conf':'27eddae09678e717b3c72f6e0e901d54a8f2c30783576a50a12b9c06ea3e95f9',
 'usr/lib/systemd/user.conf.d/90-marble-soup.conf':'3604c0f9322ac195913427cb6dd9e50240482a4f5dfab79b53e1d702a2cdea65',
}
assert not a.output.exists()
for path,digest in expected.items():
 data=subprocess.check_output(['git','-C',str(a.v9_repo),'show',revision+':device/packaging/assets/droid-config-marble/'+path])
 assert hashlib.sha256(data).hexdigest()==digest
 target=a.output/path;target.parent.mkdir(parents=True,exist_ok=True);target.write_bytes(data);target.chmod(0o644)
link=a.output/'usr/lib/environment.d/90-marble-soup.conf';link.parent.mkdir(parents=True,exist_ok=True)
os.symlink('/var/lib/environment/nemo/90-marble-soup.conf',link)
(a.output.parent/'source-lock.json').write_text(json.dumps({'revision':revision,'regular_files':expected,'new_environment_link':'/var/lib/environment/nemo/90-marble-soup.conf','existing_content_changes':0,'live_environment_reload':False},indent=2)+'\n')
print('http1_compat_payload=ready|existing_files=3-byte-identical|environment_link=restored|live_reload=0')
