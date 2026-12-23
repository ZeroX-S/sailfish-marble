#!/usr/bin/env python3
"""Model rows, independent query results, thumbnail signals, RPM rollback and controls."""
from run import *
import re,json,tempfile,runpy,io,tarfile
from pack import cache,inventory,scripts
BOOT='717ffe79-92d6-44ea-80ed-e52a7fd3abc7'
STOCK='964e545542967b6e1076e74e397a5659a30cfe39716cb1bf2eacef64cbef2215'
IMAGES=['501c645438d24119f22422615bc9bf26dc5c4aec4b613b6ded04068ecd444955',
        'cc964c2c722eaf77b11bda37c3f7064f3b160015713370f5595d75172ac34dde']
BASE='file:///home/index-test/'
CACHE='/home/index-test/.cache/org.nemomobile/thumbnails/9f/9f438b210fbab5329407c6bb2467d59113217637-128'
STATES=['base','replaced','restored','imported','moved','renamed','excluded','deleted']
A='Pictures/marble-a.png:320x192'
B='Pictures/Screenshots/marble-b.png:192x320'
C='Pictures/marble-c.png:96x72'
A2='Pictures/marble-a.png:192x320'
G='android_storage/Pictures/marble-b.png:192x320'
R='Pictures/renamed.png:96x72'
CASES=[([A],B,''),([A2],B,''),([A],B,''),([A,C],B,''),([A,C],'',G),([A,R],'',G),([R],'',G),([], '', '')]
def needed(log,*lines):
    rows=log.splitlines()
    for line in lines:need(rows.count(line)==1,line)
def query(rows):
    locations=[]
    for row in rows:
        if not row:continue
        name,dims=row.split(':')
        locations.append('  '+BASE+name+', '+dims.replace('x',', '))
    return sorted(locations or ['  None'])
def queries(log):
    observed=re.findall(r'^Results:\n((?:  [^\n]+\n)+)\n',log,re.M)
    need(len(observed)==9,'query count')
    for part,(photos,screen,android) in zip(observed,CASES[:1]+CASES):
        need(sorted(part.splitlines())==query(photos+[screen,android]),'query state mismatch')
    phases=re.findall(r'^phase=(\w+)\|model=(\d+)\|start=(\d+)\|index=(\d+)\|index_start=(\d+)\nResults:',log,re.M)
    need([p[0] for p in phases]==STATES[:-1] and len({p[1:] for p in phases})==1,'stable processes')
    need(re.findall(r'^action=(\w+)$',log,re.M)==['replace','restore','import','move','rename','exclude','delete'],'mutation order')
    events=re.findall(r'^qml: tick=(\d+)\|status=5,5,5,5\|(.+)$',log,re.M)
    need(len(events)==8==log.count('qml: tick='),'unexpected rows')
    prev=0
    for (tick,row),(photos,screen,android) in zip(events,CASES):
        need(int(tick)>prev and int(tick)<=155,'model event order')
        need(row=='photos='+','.join(photos)+'|screenshots='+screen+'|android='+android+'|videos=0','model data')
        prev=int(tick)
    return phases[0][1:]
def samples(log):
    frames=[];mtimes=[]
    pat=r'^output=(\d)\|bytes=(\d+)\|mtime=(\d+)\|checksum=([0-9a-f]{64})\nsample_begin=\1\n([a-zA-Z0-9+/=\n]+?)^sample_end=\1$'
    for i,(seq,length,modified,h,encoded) in enumerate(re.findall(pat,log,re.M),1):
        b=base64.b64decode(''.join(encoded.split()),validate=True)
        need(str(i)==seq and int(length)==len(b) and sha(b)==h==IMAGES[int(i==3)],'jpeg data')
        frames.append(b);mtimes.append(int(modified))
    need(len(frames)==4 and mtimes[0]==mtimes[1]<mtimes[2]<mtimes[3],'repeat/change/return')
    need(frames[0]==frames[1]==frames[3]!=frames[2],'matching JPEGs')
    return frames
def evidence(log,candidate):
    needed(log,'job_uid=100000|home=/home/index-test|session=disposable',
           'private_root=128MiB|home=empty|net=lo|cpu=0|display=none|input=none|audio=none|camera=none',
           'cleanup=confirmed|rc=0','model_exit=0','variant='+('candidate' if candidate else 'stock'),
           'map=/usr/lib64/libQt5DocGallery.so.5.3.1','map=/usr/lib64/libtinysparql-3.0.so.0.902.0',
           'map=/usr/lib64/qt5/plugins/platforms/libqminimal.so',
           'map=/usr/lib64/qt5/qml/QtDocGallery/libdocgalleryplugin.so',
           'map=/usr/lib64/qt5/qml/Nemo/Thumbnailer/libnemothumbnailer.so',
           'map=/usr/lib64/libnemothumbnailer-qt5.so.1.0.12',
           '6a6093261e14db955837e94115165d42b3cb052fd738e948f910144a437cfbc7  models.inc',
           '/usr/share/jolla-gallery/gallery.qml: OK','/usr/lib64/qt5/qml/Sailfish/Gallery/ThumbnailImage.qml: OK',
           "org.freedesktop.Tracker3.Miner.Files ignored-directories-with-content ['.trackerignore', 'backup.metadata', '.nomedia']",
           'org.freedesktop.Tracker3.Miner.Files enable-monitors true',
           'orphan_probe=missing|present_in_exclude=yes','post_remove_cache=present|sha256='+IMAGES[0],
           'after_missing_request=present|sha256='+IMAGES[0],'thumb_session=/usr/bin/thumbnaild',
           'This plugin does not support createPlatformOpenGLContext!',
           'org.sailfishos.silica.core: Suspicious DPI value (100.0). Check your device configuration!')
    need(not re.search(r'not_seen|[Ee]rror|not installed|cannot load|not found|WARNING|timeout\||segmentation|aborted|Invalid Fetch|BadValue',log),'runtime errors')
    states=re.findall(r'^(begin|end)='+BOOT+r'\|index=4769\|desktop=4401\|power=4\|temp=(\d+)$',log,re.M)
    need([f for f,t in states]==['begin','end'] and all(140<int(t)<350 for f,t in states),'device scope')
    library=re.findall(r'^library=(\S+?)\|pid=(\d+)\|start=(\d+)\|sha256=([0-9a-f]{64})$',log,re.M)
    need(len(library)==2 and library[0]==library[1] and library[0][3]==(CANDIDATE if candidate else STOCK),'thumbnail service')
    need(library[0][0]==('/run/gallery-library/'+LIB if candidate else '/usr/lib64/'+LIB+'.0.12'),'consumer')
    if candidate:
        needed(log,'staged=adaptation-marble-gallery-preview-1.0.12-1.aarch64|headers_before=795|files=4|production=unchanged',
               'removed=adaptation-marble-gallery-preview|headers_after=795|production=unchanged',LIB+': OK')
        need(log.index('staged=')<log.index('job_uid=')<log.index('model_exit=0')<log.index('removed=')<log.index('cleanup='),'transaction order')
    else:need('staged=' not in log and 'removed=' not in log and CANDIDATE not in log,'stock receipt')
    v=queries(log)
    frames=samples(log)
    uri=BASE+'Pictures/marble-a.png'
    requests=re.findall(r'^request=(\d)\|source=(\w+)\|modified=(\d+)\|test=(.+)$',log,re.M)
    hashes=[sha(png(320,192,0)),sha(png(192,320,1))]
    need([(n,h,t) for n,h,_,t in requests]==[(str(i),hashes[int(i==3)],k) for i,k in enumerate(('cold','repeat','replaced','restored'),1)],'sources')
    ts=[int(r[2]) for r in requests]
    need(ts[0]==ts[1]<ts[2]<ts[3],'source times')
    rows=[]
    for i in range(1,6):
        rows.append(f'reply=(uint32 {i},)')
        failed=i==5 and candidate
        body=f"Failed (uint32 {i}, ['{uri}'])" if failed else f"Ready (uint32 {i}, {{'{uri}': '{CACHE}'}})"
        rows+=['/: org.nemomobile.Thumbnailer.'+body,f'/: org.nemomobile.Thumbnailer.Finished (uint32 {i},)']
    need([s for s in log.splitlines() if s.startswith(('reply=','/: org.nemomobile.Thumbnailer.'))]==rows,'response sequence')
    return {'model_start':v[1],'index_start':v[3],'service_start':library[0][2],'rpm_rollback':candidate,
            'intervals':[int(n) for n in re.findall(r'^qml: tick=(\d+)',log,re.M)],
            'missing_response':'Failed' if candidate else 'Ready','jpeg_sha256':[sha(b) for b in frames]}

RUNS={18:'e99d618d8db4f8c1cd0e2fb166cf1e3cb7e69134eaeca735bc611370a5400c30',
    19:'8e4193aa55fa4261ea37d3645e48bb1f0d6a39677dc70eea15a5280fb240093a',
    20:'6ca03f6287803917e9229db6f53f78c395973347c304c9fb221b6772330e6229',
    21:'065e7bb4302f8cfd4512b8703448b992b8f07f1e5f7645b3202f18a04e820a11'}
check=cache['check']
def builds(d):
    src,diff=cache['derive'](d)
    need(diff==(here/'0001-nemo-skip-missing-original.patch').read_text(),'patch content')
    need(json.loads((d/'patched.json').read_text())=={k:sha(v) for k,v in src.items()},'source')
    base=d/'upstream'/cache['TAR']/'src/lib'
    with tempfile.TemporaryDirectory() as tmp:
        t=Path(tmp)/'src/lib';t.mkdir(parents=True)
        p=t/cache['CPP'];p.write_bytes((base/cache['CPP']).read_bytes())
        for args,expected in [([],src[cache['CPP']]),(['-R'],(base/cache['CPP']).read_bytes())]:
            subprocess.run(['git','apply',*args],input=diff.encode(),cwd=tmp,check=True,env=dict(os.environ,GIT_CEILING_DIRECTORIES=str(Path(tmp).parent)))
            need(p.read_bytes()==expected,'patch round trip')
    logs=[]
    for k,pin in [('build2','1e2cee0dd4e109d8f57a59c2a5971e9f3082991906f88a7eac09e701f416c742'),
                  ('pack1','6170da8715504a704bbe870a4876b53145763f9f3213092282e7374831c96abc'),
                  ('pack2','ed7789f443298486c7cbef47f87c5a8f3f8dc75683d4dfeb2a09025bd481fec2')]:
        path=d/k
        log=check(path/'build.log',pin).decode()
        ispack=k.startswith('pack')
        manifest=check(path/'inputs.sha256','bbf0dbe8b6446690c3b5293690ba9845b80d4969a5171ffa2877205dfc6c0a5a' if ispack else 'c04e6ec56cb03b2aea34ed7c4942c50724a48fa345ffae854b7d54617c1735c6')
        mapping={n:h for h,n in (x.split() for x in manifest.decode().splitlines())}
        a,b=scripts() if ispack else cache['scripts']()
        need(a.replace('MANIFEST_PIN',sha(manifest))==(path/'invoke.sh').read_text() and b==(path/'inside.sh').read_text(),'helper records')
        recipe=here/('pack.sh' if ispack else 'compile.sh')
        need(check(path/'compile.sh',mapping['compile.sh'])==recipe.read_bytes() and sha(b.encode())==mapping['inside.sh'],'script provenance')
        need('warning:' not in log and 'error:' not in log and log.endswith('exit=0\n'),'diagnostics')
        needed(log,'boot='+BOOT,'returned='+(RPM if ispack else LIB),'end='+BOOT,'production_pid=7872','final_pid=7872',
               'private_build_cleaned=yes|rc=0','input_archive=verified')
        if not ispack:
            for name,data in src.items():need(check(path/name,mapping['source/'+name])==data,name)
            check(path/LIB,CANDIDATE)
            needed(log,'api=matched|names=33|sha256=5b5dfe000bf35dc89dd2c0e94c6df616a2d2c078ce5d934c1c45a1b0db5d12b2',
                   'scope=gallery|cpu=0|jobs=1|units=2|vmem_kib=240000|caps=0|delay=2',CANDIDATE+'  '+LIB)
            libs=re.findall(r'Shared library: \[(.+?)\]',log)
            need(log.count('Library soname: ['+LIB+']')==2 and len(libs)==13 and libs[6:]==libs[:6]+['ld-linux-aarch64.so.1'],'linked libraries')
        else:
            check(path/RPM,PKG_PIN)
            for name,f in inventory(d,'build2').items():need(sha(f.read_bytes())==mapping[name],name)
            needed(log,'package='+RPM[:-4]+'|'+HEADER_PIN,'private_package=verified|scripts=0|triggers=0|system_provider=0',
                    'scope=packaging|cpu=0|caps=0|jobs=1|compiler=0|vmem_kib=196608',
                    '/usr/lib64/marble-gallery/'+LIB+'|100755|'+CANDIDATE,PKG_PIN+'  '+RPM)
        transfer=(path/'transfer.log').read_text()
        length,seconds=re.fullmatch(r'archive_bytes=(\d+)\|seconds=([0-9.]+)\|rate_limit=1048576\n',transfer).groups()
        need(int(length)/float(seconds)<1048576,'transfer')
        logs.append(k)
    return {'built':logs,'names':33,'extra_needed':libs[-1:],'library':CANDIDATE,'package':RPM[:-4],'rpm':PKG_PIN,
            'packaging_repeats':2,'library_rebuilt_identically':False,'signed':False}
def identity(d):
    pre=check(d/'index-inventory-20261219-114343.log','1dd2d79d4ecfdb7734505a506b5b010102b7a4b8dc914c6f0dc7c698153155a9').decode()
    post=check(d/'index-final-20261219-120202.log','1badfede094e846664bf8b052de9e19548cac416cf6940b219ae7de7db257426').decode()
    needed(post,'private=clean|installed=0','candidate11=preserved|end='+BOOT,STOCK+'  /usr/lib64/libnemothumbnailer-qt5.so.1.0.12')
    for data in (pre,post):
        needed(data,'boot='+BOOT+'|kernel=7.2.8|os=5.3.0.26','socket=27:5340|failed=0','files_verified=yes',
               'process=localsearch-3|pid=16571|start=4769|uid=100000','process=lipstick|pid=14607|start=4401|uid=100000')
        need('screen=4|' in data,'power')
    for label,n in [('process=',6),('installed=',10)]:
        a,b=[[s for s in t.splitlines() if s.startswith(label)] for t in (pre,post)]
        need(a==b and len(a)==n,label)
    need(post.count('.ko: OK')==6 and 'adaptation-marble-native-aw88263s-0.1-11.aarch64' in post,'audio')
    return {'processes_unchanged':6,'installed_nevras':10,'audio':11,'modules':6,'screen':4,'production_activated':False}
def controls(log,candidate):
    count=0
    for token in ('input=none','cleanup=confirmed','|desktop=4401','job_uid=100000',
                  'status=5,5,5,5','|screenshots=Pictures/','orphan_probe=missing',
                  'org.nemomobile.Thumbnailer.Finished (uint32 4,)',
                  ('Failed' if candidate else 'Ready')+' (uint32 5,','reply=(uint32 3,)','|source=',IMAGES[1],
                  'model_exit=0','models.inc','/usr/lib64/libQt5DocGallery','action=exclude','phase=restored',
                  'post_remove_cache=present','after_missing_request=present','|index_start=','Results:\n  None',
                  'qml: tick=','|sha256='+(CANDIDATE if candidate else STOCK),
                  'removed=adaptation-marble-gallery-preview' if candidate else 'variant=stock'):
        need(token in log,token)
        try:evidence(log.replace(token,'[missing]',1),candidate)
        except (ValueError,IndexError):count+=1
        else:raise ValueError('false positive '+token)
    return count
def audit(d):
    package=builds(d)
    pixels=json.loads(check(d/'pixels.json','fcb84cfd4601274121eda8dea1009737837e2db999d092018dde91c77314924f'))
    need(pixels['jpeg_sha256']==IMAGES and pixels['tested_pixels']==102400 and pixels['max_channel_error']==8,'pixels')
    check(d/'thumbnails.png',pixels['sheet_sha256'])
    results=[]
    checks=0
    for n,pin in RUNS.items():
        stage=d/f'run{n}'
        log=check(stage/'run.log',pin).decode()
        candidate=n in (19,20)
        with tempfile.TemporaryDirectory(dir=d) as folder:
            tmp=Path(folder)
            suite=build(tmp,'candidate' if candidate else 'stock',d/f'pack{n-18}'/RPM if candidate else None)
            need(suite.read_bytes()==(stage/'suite.sh').read_bytes(),'trial reproduction')
            for f in tmp.rglob('*'):
                if f.is_file():need(f.read_bytes()==(stage/f.relative_to(tmp)).read_bytes(),f.name)
        outcome=evidence(log,candidate)
        checks+=controls(log,candidate)
        results.append(outcome)
    for marker in ['model_start','index_start','service_start']:
        need(len({x[marker] for x in results})==4,'independent processes')
    return {'boot':BOOT,'post':identity(d),'package':package,'cases':results,'negatives':checks,
            'model_snapshots':len(results)*len(CASES),'private_index_queries':len(results)*9,
            'checked_thumbnails':len(results)*4,'sampled_pixels':pixels['tested_pixels'],
            'cache_files_erased_by_patch':False,'app_window':False,'real_home_used':False,
            'normal_launcher':False,'release_accepted':False,'physical_rollback':False}
if __name__=='__main__':
    print(json.dumps(audit(Path(sys.argv[1]).resolve()),sort_keys=True,indent=2))
