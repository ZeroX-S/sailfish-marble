"""Retain pinned local OBS index. A newly fetched public key is never trusted by default."""
import hashlib,sys,subprocess,shutil,gzip,xml.etree.ElementTree as ET
from pathlib import Path
d=Path(sys.argv[1]).resolve()/'obs'
raw=d.parents[2]/'marble-halium/release-5.3.0.26/metadata/halium12-obs-latest'
url=(raw/'repo-url').read_text().strip()
if url!='https://repo.sailfishos.org/obs/nemo:/devel:/hw:/halium:/12/sailfish_latest_aarch64/':raise ValueError('repository')
for n in ('repomd.xml','primary.xml.gz','repo-url'):
    if not (d/n).exists():shutil.copyfile(raw/n,d/n)
sha=lambda f:hashlib.sha256(f.read_bytes()).hexdigest()
def fetch(name,loc):
    f=d/name
    if not f.exists():
        subprocess.run(['curl','--disable','--proto','=https','--proto-redir','=https','--retry','2','-fsSL','--max-time','60','--max-filesize','2097152','-o',f,url+loc],check=True)
    return f
for target in ('repomd.xml','repomd.xml.asc','repomd.xml.key'):
    try:
        file=fetch('server-'+target,'repodata/'+target);print(target,sha(file),flush=True)
    except subprocess.CalledProcessError as e:print(target,'unavailable',e.returncode)
print('index_identical',sha(d/'repomd.xml')==sha(d/'server-repomd.xml'))
pins={'droid-config-halium-1+12.20261117105447.c5955e1-1.11.1.bso.aarch64.rpm':'cb8e34fd15e64e92368e719321a9faec0634b79c09ce63b1335202f165cd3812',
      'qt5-qpa-hwcomposer-plugin-5.6.2.26-1.3.3.bso.aarch64.rpm':'4c3c83f5f07f65d3a1b860bdab93d86a5e52aef308beaba94df53c867f2b427d'}
for name,h in pins.items():
    file=fetch(name,'aarch64/'+name)
    if sha(file)!=h:raise ValueError(name+' digest')
    print(name,h,flush=True)
