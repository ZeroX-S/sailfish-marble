from pathlib import Path
import gzip
import hashlib
import subprocess
import xml.etree.ElementTree as ET

w = Path('/var/lib/marble-hadk/build-fingerprint-v2')
repo = w/'release/rpms'
key = w/'install-root/etc/pki/rpm-gpg/gpg-pubkey-2f7da79c-5f7b0fd1.asc'
home = w/'tmp/signatures'
home.mkdir(mode=0o700,exist_ok=True)
ring = home/'jolla.gpg'
subprocess.run(['gpg','--homedir',home,'--batch','--yes','--dearmor','--output',ring,key],check=True)
found = set()
for feed in ('common','jolla'):
    meta = repo/feed/'repodata'
    index = meta/'repomd.xml'
    status = subprocess.check_output(['gpgv','--homedir',home,'--status-fd','1',
        '--keyring',ring,str(index)+'.asc',index], text=True)
    assert 'VALIDSIG BE6885DC16FA9420BA2DA558CB2904D42F7DA79C' in status
    item = ET.parse(index).find(".//{*}data[@type='primary']")
    primary = repo/feed/item.find('{*}location').get('href')
    def check(file,node):
        assert node.get('type') == 'sha256'
        assert hashlib.sha256(file.read_bytes()).hexdigest() == node.text
    check(primary,item.find('{*}checksum'))
    for pkg in ET.parse(gzip.open(primary)).getroot():
        rpm = repo/feed/pkg.find('{*}location').get('href')
        if rpm.exists():
            check(rpm,pkg.find('{*}checksum'))
            print(pkg.find('{*}checksum').text, rpm.name)
            found.add(rpm)
assert found == set(repo.rglob('*.rpm')) and len(found) == 3
