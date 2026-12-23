#!/usr/bin/env python3
"""Bytewise original vs independent kernel evidence, without editing either artifact."""
import hashlib,struct,sys,tarfile,json,re,collections
from pathlib import Path
reference='04957995ef776b5ca9bcd0b22b6cbc834be28635221ee27bffa145c8e57eb82b'
release='7.2.8-marble-hadk2'
def sha(b):return hashlib.sha256(b).hexdigest()
def require(b,what):
    if not b:raise ValueError(what)
class Inventory:
    def __init__(self,path):
        self.tar=tarfile.open(path,mode='r:')
        self.entries={}
        for member in self.tar:
            if member.isdir():continue
            require(member.isreg() and member.name.startswith('release-tree/') and '..' not in member.name,member.name)
            key=member.name[13:]
            require(key not in self.entries,key)
            self.entries[key]=member
        lines=self.tar.extractfile(self.entries['SHA256SUMS']).read()
        self.manifest=sha(lines)
        self.records={key:h for h,key in [line.split('  ') for line in lines.decode().splitlines()]}
        require(len(self.records)==len(lines.splitlines())==1416 and set(self.entries)==set(self.records)|{'SHA256SUMS'},'inventory')
    def data(self,path):
        b=self.tar.extractfile(self.entries[path]).read()
        require(sha(b)==self.records[path],path)
        return b
def note(b):
    require(b[:6]==b'\x7fELF\x02\x01' and struct.unpack_from('<H',b,18)[0]==183,'module ELF')
    start,=struct.unpack_from('<Q',b,40)
    size,count,strings=struct.unpack_from('<HHH',b,58)
    require(size==64 and strings<count and start+size*count<=len(b),'section table')
    sections=[struct.unpack_from('<IIQQQQIIQQ',b,start+size*i) for i in range(count)]
    offset,n=sections[strings][4:6]
    names=b[offset:offset+n]
    chosen=[x for x in sections if names[x[0]:].split(b'\0',1)[0]==b'.note.gnu.build-id']
    require(len(chosen)==1 and chosen[0][1]==7 and chosen[0][5]==36,'build ID section')
    offset=chosen[0][4];require(b[offset:offset+16]==magic,'GNU note')
    return offset+16
magic=struct.pack('<III',4,20,3)+b'GNU\0'
def compare_windows(a,b,windows):
    require(len(a)==len(b),'size differs')
    changed=0;offset=0
    for first in windows:
        require(first>=offset and first+20<=len(a) and a[first-16:first]==magic and b[first-16:first]==magic,'note location')
        require(a[offset:first]==b[offset:first],'outside GNU identifier')
        changed+=sum(x!=y for x,y in zip(a[first:first+20],b[first:first+20]))
        offset=first+20
    require(a[offset:]==b[offset:],'outside final GNU identifier')
    return changed
def image(a,b,smap):
    symbols={name:int(addr,16) for addr,kind,name,*_ in map(str.split,smap.decode().splitlines())}
    base=symbols['_text']
    ids={}
    for key,start,end in (('vdso64','vdso_start','vdso_end'),('vdso32','vdso32_start','vdso32_end'),('image','__start_notes','__stop_notes')):
        start=symbols[start]-base;end=symbols[end]-base
        require(0<=start<end<=len(a) and a[start:end].count(magic)==b[start:end].count(magic)==1,key)
        offset=a.index(magic,start,end)+16
        ids[key]=dict(offset=offset,old=a[offset:offset+20].hex(),new=b[offset:offset+20].hex())
    changed=compare_windows(a,b,sorted(item['offset'] for item in ids.values()))
    return dict(original=sha(a),rebuild=sha(b),size=len(a),changed_bytes=changed,notes=ids)
def verify_coverage(tree):
    obj=json.loads(tree.data('coverage.json'))
    modules=obj.pop('by_name');require(len(modules)==1393 and obj['covered']==138,'coverage')
    for entry in modules.values():
        p='lib/modules/'+release+'/'+entry['path']
        require(tree.records[p]==entry.pop('sha256'),'module identity')
    return obj,modules
def diff(old,new):
    x=Inventory(old);y=Inventory(new)
    require(x.manifest==reference and x.records.keys()==y.records.keys(),'release input')
    require(verify_coverage(x)==verify_coverage(y),'module names')
    mods=[];same=[];meta=[]
    for key in sorted(x.records):
        a=x.data(key);b=y.data(key)
        if key.endswith('.ko'):
            if a==b:same.append(key);continue
            n=note(a);require(n==note(b),key)
            count=compare_windows(a,b,[n])
            mods.append(dict(path=key,offset=n,bytes=count,old=a[n:n+20].hex(),new=b[n:n+20].hex()))
        elif a!=b:meta.append(key)
    require(len(same)+len(mods)==1393,'module count')
    require(set(meta)<={'coverage.json','metadata/board-check.log','metadata/Image'},meta)
    require(x.data('metadata/System.map')==y.data('metadata/System.map'),'symbols')
    record=image(x.data('metadata/Image'),y.data('metadata/Image'),x.data('metadata/System.map'))
    def warnings(tree):
        vals=tree.data('metadata/board-check.log').strip().split(b'\n\n')
        require(len(vals)==26 and all(z.startswith(b'WARNING: ') for z in vals),'config checker')
        return sorted(vals)
    require(warnings(x)==warnings(y),'warning content')
    return dict(baseline_manifest=x.manifest,other_manifest=y.manifest,image=record,modules=1393,identical_modules=len(same),
                module_build_ids_only=len(mods),module_changes=mods,other_changes=meta,config_warnings=26,
                same_module_abi=True,same_payload_bytes=not mods and record['changed_bytes']==0,
                identical_manifest=x.manifest==y.manifest,passed_hardware=False)
if __name__=='__main__':print(json.dumps(diff(*map(Path,sys.argv[1:])),sort_keys=True,indent=2))
