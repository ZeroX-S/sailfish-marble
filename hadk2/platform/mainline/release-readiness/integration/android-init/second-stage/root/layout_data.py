"""Read only a private, unbooted SFOS image capture. No host extraction."""
from pathlib import Path
import re,json,sys,hashlib,gzip,stat,collections
from capture import checked,need,sha,BATCH,records,scope,content,assemble,checksum
BOOT='717ffe79-92d6-44ea-80ed-e52a7fd3abc7'
TARGET='/var/lib/marble-halium/partitions'
APP='adaptation-marble-init-policy'
POLICY='/usr/share/marble-init-policy'
ROLES='libhybris libhybris-libEGL libhybris-libGLESv2 libhybris-libhardware libhybris-libsync libhybris-libwayland-egl'.split()
def unique(text,reg):
    row,=re.findall('^'+reg+'$',text,flags=re.M)
    return row
def filename(p):
    need(len(p.encode())<4096 and p.startswith('/') and (p=='/' or not set(p[1:].split('/'))&{'','.','..'})
         and not any(v in p for v in '\0\r\t\n'),'invalid path')
    return p
def digest(v):
    return bool(re.fullmatch('[0-9a-f]{64}',v))
def parse(changes,known):
    entries={};extra={}
    count=collections.Counter();inodes=collections.defaultdict(list)
    total=0;unknown=0;inline=0;attr=0
    def put(body):
        if not body:return {}
        result={}
        for pair in body.split(','):
            key,value=pair.split('=')
            need(re.fullmatch(r'(security|system|user|trusted)\.[\w.-]+',key) and key not in result and
                 re.fullmatch('[0-9a-f]*',value) and len(value)%2==0 and len(value)<8200,'invalid extended attribute')
            result[key]=value
        return result
    with gzip.open(changes,'rb') as raw:
        while row:=raw.readline(32768):
            need(len(entries)<75000 and row.endswith(b'\n'),'malformed header')
            parts=row[:-1].decode().split('\t')
            need(len(parts)==13,'fields')
            kind,mode,uid,gid,mtime,inode,nlink,size,h,ship,attrs,to,p=parts
            filename(p)
            need(p not in entries and kind in ('d','l','f') and ship in ('0','1') and
                 re.fullmatch(r'[1-9]\d*:[1-9]\d*',inode),'identity')
            need(0<=int(mode,8)<=0o7777 and 0<=int(uid)<1000000 and 0<=int(gid)<1000000 and
                 0<=int(mtime)<=4102444800 and 1<=int(nlink)<100000 and 0<=int(size)<=200*1024**2,'limits')
            n=int(size);count[kind]+=1
            annotation=put(attrs)
            attr+=len(annotation)
            if kind=='f':
                need(not to and digest(h) and (ship=='0')==(h in known),'content reference')
                total+=n
                if ship=='1':
                    inline+=1;unknown+=n
                    need(unknown<=96*1024**2,'cap')
                    body=raw.read(n)
                    need(len(body)==n and sha(body)==h,'changed delta')
                    if h in extra:need(extra[h]==body,'inconsistent digest')
                    extra[h]=body
                inodes[inode].append(p)
            else:
                need(h=='-' and not n and ship=='0' and bool(to)==(kind=='l'),'marker')
                if kind=='l':need(len(to)<4096 and '\0' not in to,'target')
            entries[p]=dict(kind=kind,mode=int(mode,8),uid=int(uid),gid=int(gid),mtime=int(mtime),inode=inode,
                            nlink=int(nlink),size=n,digest=h,xattrs=annotation,link=to)
        need(raw.tell()<125000000,'capture bound')
    hardlinks=0
    for paths in inodes.values():
        item=entries[paths[0]]
        need(len(paths)==item['nlink'] and all(entries[v]==item for v in paths),'hard link set')
        if len(paths)>1:hardlinks+=len(paths)
        for p in sorted(paths)[1:]:
            entries[p]=dict(item,kind='h',link=sorted(paths)[0])
    need('/' in entries and entries['/']['kind']=='d' and entries['/']['mode']==0o755,'root')
    for path,item in entries.items():
        parent=path.rsplit('/',1)[0] or '/'
        need(parent in entries and entries[parent]['kind']=='d','indirect parent '+path)
    return entries,extra,dict(objects=len(entries),files=count['f'],dirs=count['d'],links=count['l'],extra=unknown,
                              inline=inline,bytes=total,hardlinks=hardlinks,attrs=attr)
def guards(d,entries):
    spec=json.loads(checked(d/'control10/manifest.json','3ecd3fa7e6ba72066ba097b1a288f981b19adb551970d9ec2f6bfefd39842392'))
    plan=json.loads(checked(d/'release10/trial-layout.json','fe746ba9ac2433f74578e2b0dafef970966ebf2a7054c7beaf3d188cabef4e90'))
    current=plan['profile']
    for path,x in spec['root_files'].items():
        v=entries[path]
        need(v['kind']=='f' and v['mode']==int(x['mode'],8) and v['uid']==v['gid']==0 and v['size']==x['size'] and
            v['digest']==x['digest'] and v['nlink']==1,path)
    for path,link in {**spec['links'],**current['mask'],**current['wants'],'/apex':'/android/apex',
                       '/vendor':'/android/vendor','/system':'/android/system'}.items():
        v=entries[path]
        need(v['kind']=='l' and v['uid']==0 and v['link']==link,'wrong link '+path)
    for path,txt in current['files'].items():
        need(entries[path]['digest']==sha(txt.encode()) and entries[path]['mode']==0o644,path)
    for key in ['dev','proc','run','sys','android']:
        path='/'+key
        need(entries[path]['kind']=='d' and not any(k.startswith(path+'/') for k in entries),'live submount')
    need([k for k in entries if k.startswith('/home/')]==['/home/appsupport-root'] and
         entries['/home/appsupport-root']['kind']=='d','home')
    need(entries['/etc/machine-id']['size']==0 and entries['/etc/machine-id']['kind']=='f','identity')
    for k in entries:
        need(not k.startswith(('/root/.ssh','/etc/ssh/ssh_host_','/var/lib/connman/','/var/lib/sailfish-fpd/templates/')),'runtime artifacts')
    need('/etc/marble-trial9' not in entries and '/etc/hostname' not in entries and '/etc/marble-trial10' in entries,'profile')
    for path in list(current['remove_if_equal'])+list(current['omit']):need(path not in entries,'unexpected enablement')
    jobs=[p for p,v in entries.items() if p.startswith('/etc/oneshot.d/0/') and v['kind']=='l']
    expected=(d.parent/'first-boot-20261219/case5/tests/jobs').read_text().splitlines()
    need(sorted(jobs)==sorted('/etc/oneshot.d/'+p for p in expected) and len(jobs)==9,'initial queue')
    for path in jobs:need(entries[path]['link']=='/usr/lib/oneshot.d/'+path.split('/')[-1],'wrong job')
    modules={k for k in entries if k.startswith('/lib/modules/7.2.8-marble-hadk2/') and k.endswith('.ko')}
    audio={k for k in entries if k.startswith('/usr/share/marble-native-aw88263s/') and k.endswith('.ko')}
    need(len(modules)==1393 and len(audio)==6,'kernel payload')
    intent={'kernel-adaptation-halium-marble-hadk2','adaptation-marble-native-aw88263s',APP,*ROLES}
    seen=set()
    for r in records(d):
        if r['name'] not in intent:continue
        tags=assemble.read_package(d.parent,r)
        for p,m,to,h,flags in assemble.rpm_files(tags):
            if flags&64 or not stat.S_ISREG(m):continue
            need(p in entries and entries[p]['digest']==h and entries[p]['mode']==stat.S_IMODE(m),p)
            seen.add(p)
    need(modules|audio<=seen,'missing checks')
    return dict(guard_files=len(spec['root_files']),guard_links=len(spec['links']),unit_masks=len(current['mask']),
        wants=len(current['wants']),linux_modules=len(modules),early_jobs=len(jobs),audio=11,audio_modules=len(audio),
        libhybris_packages=len(ROLES),checked_rpm_files=len(seen),fresh_account=True,systemd_started=False)
def actual(d,case):
    path=scope(d)/case
    need(re.fullmatch(r'case[0-9]+',case),'scope')
    log=(path/'filtered.log').read_text()
    artifact=path/'changes.gz'
    need(not artifact.is_symlink() and artifact.is_file() and artifact.stat().st_mode&0o077==0,'private archive')
    size,h=unique(log,r'compressed=(\d+)\|hash=(\w+)')
    need(artifact.stat().st_size==int(size) and checksum(artifact)==h,'transfer')
    pins=content(d)
    need(pins==(path/'known').read_bytes(),'content table')
    entries,extra,counts=parse(artifact,set(pins.decode().splitlines()))
    need('snapshot_ok=1|'+('|'.join(f'{k}={v}' for k,v in counts.items())) in log.splitlines(),'metadata totals')
    need(log.startswith('boot='+BOOT+'|container=1445\n') and log.endswith('phone_exit=0\n') and
         'complete_install=797|base_headers_imported=0|triggers=enabled|target_rpm_count=797' in log and
         'snapshot_cleanup=1|retained_target=unchanged' in log and 'clean=0|screen=4' in log,'transaction')
    status=guards(d,entries)
    return entries,extra,{**counts,**status,'capture':h,'role':'unbooted-private-sfos','release':False}
if __name__=='__main__':
    d=Path(sys.argv[1]).resolve()
    records_found,delta,info=actual(d,sys.argv[2])
    print(json.dumps(info,indent=2,sort_keys=True))
