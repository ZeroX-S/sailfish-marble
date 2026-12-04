"""Verify the repository signatures and follow the signed digest chain to each RPM."""
from pathlib import Path
import gzip
import hashlib
import subprocess
import xml.etree.ElementTree as ET

w = Path('/var/lib/marble-hadk/build-fingerprint')
def sha(p):
    return hashlib.sha256(p.read_bytes()).hexdigest()
def require(ok, msg):
    if not ok:
        raise ValueError(msg)
# Use the release key already installed in the fixture. The source of trust is
# independent of the repomd.xml.key distributed alongside the metadata.
key = w/'sf/etc/pki/rpm-gpg/gpg-pubkey-2f7da79c-5f7b0fd1.asc'
ring = w/'tmp/jolla.gpg'
subprocess.run(['gpg','--batch','--yes','--dearmor','--output',ring,key],check=True)
names = {'sailfish-fpd', 'sailfish-fpd-slave-binder', 'ssu-vendor-data-jolla', 'sailfish-devicelock-fpd'}
found = set()
for repo in ('jolla','common','apps','hotfixes'):
    root = w/'release/rpms'/repo
    metadata = root/'repodata' if root.is_dir() else w/'sf/var/cache/zypp/raw'/repo/'repodata'
    index = metadata/'repomd.xml'
    signed = subprocess.check_output(['gpgv','--status-fd','1','--keyring',ring,str(index)+'.asc',index],text=True)
    require('VALIDSIG BE6885DC16FA9420BA2DA558CB2904D42F7DA79C' in signed,repo)
    item = ET.parse(index).find(".//{*}data[@type='primary']")
    checksum = item.find('{*}checksum')
    primary = metadata/item.find('{*}location').get('href').split('/')[-1]
    require(checksum.get('type') == 'sha256' and sha(primary) == checksum.text, primary)
    for pkg in ET.parse(gzip.open(primary)).getroot():
        name = pkg.findtext('{*}name')
        require(name != 'sailfish-fpd-community', f'update audit: {repo} provides community')
        if name not in names: continue
        path = pkg.find('{*}location').get('href')
        file = (w/'inspection' if name == 'sailfish-devicelock-fpd' else root)/path
        checksum = pkg.find('{*}checksum')
        require(checksum.get('type') == 'sha256' and sha(file) == checksum.text,file)
        print(repo, sha(file), file.name, flush=True)
        found.add(name)
require(found == names, found)
print('4 release metadata signatures verified; community absent from all four indexes')

