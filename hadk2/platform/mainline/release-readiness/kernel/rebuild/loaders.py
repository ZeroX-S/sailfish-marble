"""Construct a non-deployable packaging input tree, never alter the actual root.

In audit mode only check version matchers and stale-digest relationships.
In stage mode require verified coverage.json and a full module tree plus
fresh build-id metadata. Leave the original files and all audio controls intact.
"""
from pathlib import Path
from collections import defaultdict
import argparse,hashlib,json,re,shutil,subprocess,tempfile

OLD='7.2.8'
NEW='7.2.8-marble-hadk1'
here=Path(__file__).resolve().parent
def required(condition,detail):
    if not condition:raise ValueError(detail)
def sha(b):return hashlib.sha256(b).hexdigest()
def canon(filename):
    return Path(filename).name.removesuffix('.ko').replace('-','_')

def check_inputs(d):
    loaded=json.loads((here/'loader-index.json').read_text())
    required(len(loaded)==59,'expected 59 pinned files')
    data={}
    for path,rec in loaded.items():
        local=d/'old-root'/path[1:]
        required(path.startswith(('/usr/libexec/marble-','/usr/share/marble-')) and '..' not in path,path)
        required(local.is_file() and not local.is_symlink(),path)
        b=local.read_bytes()
        required(sha(b)==rec['sha256'],path)
        required(f"{local.stat().st_mode & 0o777:o}"==rec['mode'],path)
        data[path]=b.decode()
    evidence=(d/'current-boundaries.log').read_bytes()
    required(sha(evidence)=='351e348d79c2a81040800f8c7681154024ea712d6329236d29d171aac8598675','unverified payload inventory')
    copies={line.split('|')[1]:line.split('|')[2] for line in evidence.decode().splitlines() if line.startswith('payload|')}
    required(len(copies)==96,'unexpected number of module files')
    # HWC stages its KGSL and evdev from /var/lib, outside the two package
    # directories. Require both copies to equal the release module digests.
    hwc={
        "gpu/msm_kgsl.ko":"1f2531ac75ddad3fb1cf34ca56fabaf5400c9773f9b5c0a768c5794d0acb944a",
        "evdev.ko":"310fac90843462d582681a723f8d93a58ea8f457536e84b6cd950d116ef0eb92"}
    copies.update({'/var/lib/marble-halium/hwc2/assets/'+k:v for k,v in hwc.items()})
    by_name=defaultdict(set)
    for k,h in copies.items():by_name[canon(k)].add(h)
    return loaded,data,copies,by_name

def inspect(d,release=None,out=None):
    loaded,base,copies,names=check_inputs(d)
    plans={}
    file_digests={}
    note=None
    mods={}
    stage=release is not None
    if stage:
        required(out is not None and not out.exists() and not out.is_symlink(),'new output path required')
        cov=json.loads((release/'coverage.json').read_text())
        required(cov['release']==NEW and cov['covered']==138 and cov['payloads']==96,'release mismatch')
        mods=cov['by_name']
        required(all(n in mods for n in names),'rebuilt module missing')
        for k,info in mods.items():
            name=info['path']
            required(not name.startswith('/') and '..' not in name and k==canon(name),name)
            p=release/'lib/modules'/NEW/name
            required(not p.is_symlink() and p.is_file() and sha(p.read_bytes())==info['sha256'],name)
        from elftools.elf.elffile import ELFFile
        with (release/'lib/modules'/NEW/mods['ipa']['path']).open('rb') as stream:
            section=ELFFile(stream).get_section_by_name('.note.gnu.build-id')
            required(section and section.data_size>=20,'IPA needs a build ID')
            note=sha(section.data())
    def module_hash(name):
        key=canon(name)
        return mods[key]['sha256'] if stage else 'PENDING('+key+')'
    def is_manifest(path):return path.endswith(('.sha256','/SHA256SUMS','.load'))
    scripts={k:v for k,v in base.items() if not is_manifest(k)}
    guards=0
    for k,s in scripts.items():
        required(s.count(OLD)==1,k)
        if 'uname -r' in s and OLD in s:guards+=1
        else:required('/lib/modules/7.2.8/kernel/net/tipc/tipc.ko' in s,k)
        plans[k]=s.replace(OLD,NEW)
    refs=0
    checks=0
    direct=0
    relative=0
    lookups=[]
    # Recompute dependent script digests after both version checks and paths
    # have changed. Iterate until no reference to the old payload remains.
    for _ in range(len(scripts)):
        changed=False
        for k,s in list(plans.items()):
            for dep in scripts:
                h=loaded[dep]['sha256']
                if h in s:
                    s=s.replace(h,sha(plans[dep].encode()))
                    refs+=1;changed=True
            plans[k]=s
        if not changed:break
    required(guards==35 and refs==2,'guard/digest inventory changed')
    for k,s in plans.items():
        # Each actual release comparison must accept only the new release.
        subprocess.run(['sh','-n'],input=s,text=True,check=True)
        if 'uname -r' in base[k]:
            line=next(x for x in s.splitlines() if NEW in x)
            cond=next(x for x in re.findall(r'\[ [^\]]+ \]',line) if NEW in x)
            for value,accept in ((NEW,True),(OLD,False),(NEW+'-other',False)):
                test=cond.replace('$(uname -r)',value).replace('$(id -u)','0').replace('$(uname -m)','aarch64')
                required('$' not in test and re.fullmatch(r'\[ ["a-zA-Z0-9: ._=-]+ \]',test),cond)
                result=subprocess.run(['sh','-c',test]).returncode
                required(result==(0 if accept else 1),(k,value,result))
                checks+=1
        file_digests[loaded[k]['sha256']]=sha(s.encode())
    for k,s in base.items():
        if k in scripts:continue
        if k.endswith('.load'):
            plans[k]=s
            continue
        new=[]
        for line in s.splitlines(keepends=True):
            line0=line
            if k.endswith('/tipc-module.sha256'):
                required(re.fullmatch('[a-f0-9]{64}\\n?',line) is not None,k)
                line=line.replace(line.strip(),module_hash('tipc.ko'))
            elif k.endswith('/ipa-build-id.sha256'):
                required(line.endswith('  /sys/module/ipa/notes/.note.gnu.build-id\n'),k)
                line=(note or 'PENDING(ipa-build-id)')+line[64:]
            elif line.rstrip().endswith('.ko'):
                h,name=line.split()
                required(len(h)==64 and '..' not in name,name)
                if name.startswith('/'):
                    required(name.startswith('/usr/lib/modules/'+OLD+'/'),name)
                    direct+=1
                    if stage:required(mods[canon(name)]['path']==name.split('/'+OLD+'/')[1],name)
                else:
                    relative+=1
                    required(h in names[canon(name)],name)
                lookups.append(canon(name))
                line=line.replace(h,module_hash(name),1).replace('/'+OLD+'/','/'+NEW+'/')
            elif line[:64] in file_digests:
                line=file_digests[line[:64]]+line[64:]
                refs+=1
            if stage and line!=line0:required(re.fullmatch('[a-f0-9]{64}',line[:64]),k)
            new.append(line)
        plans[k]=''.join(new)
    required((direct,relative,refs,checks)==(24,124,3,105),(direct,relative,refs,checks))
    required(all(not re.search(r'7\.2\.8(?!-marble-hadk1)',s) for s in plans.values()),'old kernel reference')
    summary=dict(release=NEW,script_files=len(scripts),exact_guards=guards,guard_tests=checks,hash_edges=refs,
                 manifest_files=len(base)-len(scripts),module_references=len(lookups),radio_immutable_paths=direct,
                 bundled_files=len(copies),module_names=len(names),divergent_sources=sorted(k for k,v in names.items() if len(v)>1),
                 packages=sorted(set(m['pkg'] for m in loaded.values())),staged=stage,phone_install=False,
                 scope='unsigned staging inputs only, no boot, flash, audio routing or application changes')
    if stage:
        # Output is a manifest migration preview. Resolve each duplicated
        # payload to a single rebuilt module while preserving the load lists.
        required(set(plans)==set(loaded),'incomplete output')
        with tempfile.TemporaryDirectory(dir=out.parent) as t:
            top=Path(t)/'files'
            for path,data in plans.items():
                required('PENDING(' not in data,path)
                f=top/path[1:]
                f.parent.mkdir(parents=True,exist_ok=True)
                f.write_text(data)
                f.chmod(int(loaded[path]['mode'],8))
            for path in copies:
                required(path.startswith(('/usr/libexec/marble-','/usr/share/marble-','/var/lib/marble-halium/hwc2/assets/')) and '..' not in path,path)
                src=release/'lib/modules'/NEW/mods[canon(path)]['path']
                f=top/path[1:]
                f.parent.mkdir(parents=True,exist_ok=True)
                shutil.copyfile(src,f)
                f.chmod(0o644)
            top.rename(out)
    return summary
if __name__=='__main__':
    cli=argparse.ArgumentParser(description=__doc__)
    cli.add_argument('inventory',type=Path)
    cli.add_argument('--release',type=Path)
    cli.add_argument('--stage',type=Path)
    p=cli.parse_args()
    required(bool(p.stage)==bool(p.release),'--release and --stage required together')
    print(json.dumps(inspect(p.inventory,p.release,p.stage),indent=2,sort_keys=True))
