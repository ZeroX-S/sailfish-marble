#!/usr/bin/env python3
"""Read only the three already extracted software trees from a stopped build VM.
No disk mounts, VM starts, write mode, arbitrary paths or data-partition access.
"""
import os,sys,re,hashlib,struct,subprocess,time,json,collections,base64,stat,tempfile
from pathlib import Path
disk=Path.home()/'.lima/marble-hadk/disk'
debugfs=Path('/opt/homebrew/opt/e2fsprogs/sbin/debugfs')
OFFSET=1074790400
ROOT='/var/tmp/marble-kabi.PJh4cXte/standalone/private/'
RECORD=ROOT+'extract.5rtg4hOr/'
BASE=ROOT+'partitions/'
TAGS=['odm','system','vendor']
TALLY={'odm':(39,44,44),'system':(2124,2725,2727),'vendor':(4537,5077,5087)}
def need(x,why):
    if not x:raise ValueError(why)
def sha(x):return hashlib.sha256(x).hexdigest()
def pin(p,h):
    need(p.is_file() and not p.is_symlink() and p.stat().st_size<12*1024**2,p.name)
    data=p.read_bytes()
    need(sha(data)==h,p.name)
    return data
def identity():
    state=subprocess.run(['limactl','list','marble-hadk','--format','{{.Name}} {{.Status}} {{.VMType}}'],check=True,capture_output=True,text=True,timeout=7)
    need(state.stdout.strip()=='marble-hadk Stopped vz' and disk.is_file() and not disk.is_symlink(),'only inspect a stopped build target')
    st=disk.stat()
    with disk.open('rb') as f:
        f.seek(512);header=f.read(512)
        need(header[:8]==b'EFI PART' and struct.unpack_from('<QII',header,72)==(2,128,128),'disk layout')
        f.seek(1024+32);first,last=struct.unpack('<QQ',f.read(16))
        need(first*512==OFFSET and (last-first+1)==668989407,'unexpected root')
        f.seek(OFFSET+1024+56)
        need(f.read(2)==b'\x53\xef','not ext4')
    return st.st_dev,st.st_ino,st.st_size,st.st_mtime_ns
def reader(commands,offset=OFFSET):
    items=['nice','-n','19',str(debugfs),'-c','-f','-',str(disk)+'?offset='+str(offset)]
    data=('\n'.join(commands)+'\n').encode()
    run=subprocess.run(items,input=data,capture_output=True,timeout=24,check=True)
    need(re.fullmatch(rb'debugfs [^\n]+\n',run.stderr),run.stderr[:150])
    lines=run.stdout.split(b'debugfs: ')
    need(len(lines)==len(commands)+1 and not lines[0],'batch framing')
    for cmd,part in zip(commands,lines[1:],strict=True):
        echo,rest=part.split(b'\n',1)
        need(echo.decode()==cmd,'command mismatch')
        yield rest
def read_inodes(part,table):
    expected={k for k,v in table.items() if v[0]=='d'}
    assignments={};active={'.'}
    for level in range(32):
        order=sorted(active)
        if not order:break
        batch=['ls -p '+(BASE+part if k=='.' else '<'+assignments[k]+'>') for k in order]
        active=set()
        for parent,data in zip(order,reader(batch),strict=True):
            self_seen=False
            for row in data.decode().splitlines():
                if not row:continue
                m=re.fullmatch(r'/(\d+)/([0-7]+)/(\d+)/(\d+)/([^/]+)/(\d*)/',row)
                need(m,'invalid directory entry '+str(row[:72]))
                ino,mode,uid,gid,key,size=m.groups()
                if key=='..':continue
                if key=='.':
                    if parent=='.':assignments[parent]=ino
                    need(not self_seen and assignments[parent]==ino,'self mismatch')
                    self_seen=True;continue
                path=parent+'/'+key
                need(path in table and path not in assignments,'path mismatch '+path)
                raw=int(mode,8)
                fmt={stat.S_IFDIR:'d',stat.S_IFLNK:'l',stat.S_IFREG:'f'}.get(stat.S_IFMT(raw))
                need(table[path][:4]==[fmt,format(stat.S_IMODE(raw),'o'),uid,gid],'mode mismatch '+path)
                assignments[path]=ino
                if fmt=='d':active.add(path)
            need(self_seen,'incomplete listing')
            expected.remove(parent)
        time.sleep(.03)
    need(not expected and table.keys()==assignments.keys() and len(set(assignments.values()))==len(assignments),'tree contents')
    return assignments
def read_attrs(entries):
    rows=sorted(entries.items())
    attrs={k:{} for k,_ in rows}
    for pos in range(0,len(rows),160):
        part=rows[pos:pos+160]
        requests=[]
        for (k,ino),data in zip(part,reader(['ea_list <'+i+'>' for k,i in part]),strict=True):
            lines=data.decode().strip().splitlines()
            need(lines and lines[0]=='Extended attributes:',k+' no xattrs')
            for line in lines[1:]:
                match=re.fullmatch(r'  (security[.](?:selinux|capability)) \((\d+)\)(?: = .*)?',line)
                need(match,'nonstandard attributes in '+k)
                attr,n=match.groups();requests.append((k,ino,attr,int(n)))
        got=reader([f'ea_get -x <{i}> {key}' for k,i,key,n in requests])
        for (path,ino,attr,count),out in zip(requests,got,strict=True):
            header,body=out.decode().strip().split(' = ',1)
            raw=bytes.fromhex(body)
            need(header==attr+' ('+str(count)+')' and len(raw)==count and attr not in attrs[path],'invalid output')
            if attr=='security.selinux':
                need(re.fullmatch(rb'u:object_r:[A-Za-z0-9_-]+:s0\x00?',raw),'unknown label in '+path+' '+repr(raw[:75]))
            else:need(len(raw) in (12,20,24),'capability metadata')
            attrs[path][attr]=raw.hex()
        time.sleep(.06)
    return attrs
def table(raw):
    items={}
    for line in raw.decode().splitlines():
        info=line.split('|')
        need(len(info)==6 and info[0] in ('d','l','f') and info[4] not in items,'metadata grammar')
        path=info[4]
        need((path=='.' or path.startswith('./')) and '..' not in path.split('/') and
             not any(c in path for c in ['\n','\r','\0']),'untrusted path')
        items[path]=info
    return items
def run(d,name):
    need(d.name=='halium-loops-20261219' and not os.getuid()==0 and re.fullmatch('source[0-9]+',name),'path')
    prior=identity()
    log=pin(d.parent/'standalone-20261219/extract3.log','c698b475be5361f48e1416c8e10499d723bc0583f3b26478a981ff3f8a0fe93f').decode()
    hashes={k:h for h,k in re.findall(r'^([a-f0-9]{64})  ((?:system|odm|vendor)[.]\S+)$',log,re.M)}
    need(len(hashes)==9,'source manifests')
    dest=d/name;dest.mkdir()
    summary={}
    for part in TAGS:
        need(identity()==prior,'VM disk changed')
        expected,n,count=TALLY[part]
        for suffix in ('sha256','meta','copy.meta'):
            key=part+'.'+suffix
            result=next(reader(['cat '+RECORD+key]))
            need(len(result)<900000 and sha(result)==hashes[key],'backup '+key)
            (dest/key).write_bytes(result)
        tree=table((dest/(part+'.copy.meta')).read_bytes())
        need(len(tree)==n and sum(r[0]=='f' for r in tree.values())==expected,'counts')
        nodes=read_inodes(part,tree)
        attrs=read_attrs(nodes)
        sums=collections.Counter(k for files in attrs.values() for k in files)
        need(sum(sums.values())==count and sums['security.selinux']==n,'attribute count mismatch')
        encoded=(json.dumps(attrs,sort_keys=True,separators=(',',':'))+'\n').encode()
        (dest/(part+'.xattrs.json')).write_bytes(encoded)
        summary[part]=dict(entries=n,files=expected,xattrs=sums,sha256=sha(encoded))
        print(part,summary[part],flush=True)
    need(identity()==prior,'disk changed')
    (dest/'report.json').write_text(json.dumps(dict(manifests=hashes,files=summary,mode='stopped-vm-read-only',vm_started=False),
        indent=2,sort_keys=True)+'\n')
if __name__=='__main__':
    os.umask(0o077);run(Path(sys.argv[1]).resolve(),sys.argv[2])
