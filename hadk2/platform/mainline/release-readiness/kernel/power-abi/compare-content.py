#!/usr/bin/env python3
"""Classify build-id differences without editing an object, file or digest."""
from pathlib import Path
import hashlib,json,sys,struct,re
from elftools.elf.elffile import ELFFile
def need(value,why):
    if not value:raise ValueError(why)
def sha(data):return hashlib.sha256(data).hexdigest()
def inventory(root):
    lines=(root/'SHA256SUMS').read_text().splitlines()
    data={line[66:]:line[:64] for line in lines}
    need(len(lines)==len(data)==1416,'count')
    for path,h in data.items():
        f=root/path
        need(f.resolve().is_relative_to(root.resolve()) and not f.is_symlink() and sha(f.read_bytes())==h,path)
    return data
def ranges(blob,offsets):
    return [(p,p+20) for p in sorted(offsets) if p>=16 and p+20<=len(blob) and
            blob[p-16:p]==struct.pack('<III4s',4,20,3,b'GNU\0')]
def compare(old,new,allowed):
    x=old.read_bytes();y=new.read_bytes()
    need(len(x)==len(y),old)
    areas=ranges(x,allowed)
    need(areas==ranges(y,allowed) and len(areas)==len(allowed),'unexpected ELF notes '+str(old))
    start=0; ids=[]
    for a,b in areas:
        need(x[start:a]==y[start:a],(old,'unexpected difference',start,a))
        ids.append(dict(offset=a,before=x[a:b].hex(),after=y[a:b].hex()))
        start=b
    need(x[start:]==y[start:],(old,'ELF payload'))
    return ids
def offsets(file):
    with file.open('rb') as fd:
        elf=ELFFile(fd);sec=elf.get_section_by_name('.note.gnu.build-id')
        need(sec and sec.data_size==36 and elf.header.e_machine=='EM_AARCH64',file)
        return [sec.header.sh_offset+16]
def analyze(old,new):
    src=inventory(old);fresh=inventory(new)
    need(src.keys()==fresh.keys(),'path set')
    mods=sorted(k for k in src if k.endswith('.ko'))
    need(len(mods)==1393,'count')
    entries={}
    for key in mods:
        if fresh[key]==src[key]:continue
        a=offsets(old/key);b=offsets(new/key)
        need(a==b,key)
        entries[key]=compare(old/key,new/key,a)[0]
    image='metadata/Image'
    diffs=[k for k in src if k not in mods and fresh[k]!=src[k]]
    details={}
    if image in diffs:
        loc=[0x191c2f0,0x191e28c,0x2941530]
        details['image_ids']=compare(old/image,new/image,loc)
        details['image_differences']=sum(a!=b for r in details['image_ids'] for a,b in zip(bytes.fromhex(r['before']),bytes.fromhex(r['after'])))
    for field in ('metadata/.config','metadata/System.map','metadata/sm8475-xiaomi-marble.dtb','Module.symvers','metadata/board-coverage.log','metadata/board-crcs.log'):
        need(fresh[field]==src[field],field)
    for key in ('lib/modules/7.2.8-marble-hadk2/modules.dep','lib/modules/7.2.8-marble-hadk2/modules.alias'):
        need(src[key]==fresh[key],key)
    if 'coverage.json' in diffs:
        a,b=[json.loads((root/'coverage.json').read_text()) for root in (old,new)]
        for key in ('release','module_count','covered','builtins_for_live','payloads','device_tested'):need(a[key]==b[key],key)
        need(a['by_name'].keys()==b['by_name'].keys(),'coverage names')
        for key in a['by_name']:
            x=a['by_name'][key];y=b['by_name'][key]
            if x==y:continue
            need(x['sha256']!=y['sha256'] and {k for k in x if x[k]!=y[k]}=={'sha256'},(key,x,y))
    return dict(clean_image=fresh[image],prior_image=src[image],total_files=len(fresh),identical_modules=len(mods)-len(entries),
                module_note_only=len(entries),non_module_changes=diffs,notes=entries,**details)
if __name__=='__main__':print(json.dumps(analyze(*[Path(x) for x in sys.argv[1:]]),sort_keys=True,indent=2))
