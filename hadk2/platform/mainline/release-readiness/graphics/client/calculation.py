#!/usr/bin/env python3
"""Evaluate actual private calculator windows, their Covers, and KGSL lifetimes."""
from audit import *
from calculator import assemble,EXE,FOCUS_EXE
from preview import pgm,output
import runpy,gzip
calc=runpy.run_path(str(here/'calc-build.py'))
REC=[
 '9950ba5cd19e7080a9d19e1f07e726aa9025864052d8bbce125434173e611e67',
 '76a3a0f7d7dce8e2759ff4bee21dd6173b771ef9a5da26d1888f48356d5158af',
 '632668f34129e8ccc6bc0d0e3c502cb069386b0522a05c29819a308ab898acad',
 'c215d877f7c9ff9f63ae3e96fe10b3cf522246f12c0fdc31b665d65ccbe333d8',
 '8eb07720db14276263899ff381ffadfb8857a5de32c4d003cc5277a3fe392bba',
 '288b259b00909e71c4d923f8cd541f2b74ba1e4c1286227e2331db6175e5a867']
KEYS=[[2,78,3,28],[2,78,4,28],[4,28],[5,28]]
def sha256(b):return hashlib.sha256(b).hexdigest()
def cover(folder,n,i):
    filename=f'{n}-c{i}.pgm'
    raw=gzip.decompress((folder/(filename+'.gz')).read_bytes())
    check(raw.startswith(b'P5\n456 730\n255\n') and len(raw)==332895,'cover geometry')
    exact((folder/'suite.log').read_text(),f'isolated_frame={filename}|sha256='+sha256(raw))
    return raw[15:]
def glyph(b):
    # Final result square is lighter than the operands. The onboarding
    # hint can shift it up, so find the baseline separately in each view.
    points=set()
    for y in range(500,1200):
        row=b[y*1080+899:y*1080+1038]
        if min(row)<75 or max(row)-min(row)<=28:continue
        threshold=(row[0]+max(row))//2
        points.update((x,y) for x,value in enumerate(row) if value>threshold)
    check(550<len(points)<900,'result area')
    base=min(y for x,y in points)
    check(60<=max(y for x,y in points)-base<72,'glyph height')
    return base,{(x,y-base) for x,y in points}
def iou(a,b):return round(len(a&b)/len(a|b),6)
def compare_glyphs(buffers):
    results=[glyph(b) for b in buffers]
    masks=[m for top,m in results]
    similarity=[iou(masks[0],masks[2]),iou(masks[1],masks[3])]
    swapped=[iou(masks[0],masks[3]),iou(masks[1],masks[2])]
    check(min(similarity)>=.985 and max(swapped)<.3,'arithmetic outcome')
    return dict(result_y=[top for top,m in results],reference_similarity=similarity,wrong_answer_similarity=swapped)
def compare_keys(frames,template):
    check(len(frames)==5 and frames[0]==frames[2]==frames[4],'whole window restoration')
    check(len(set(frames))==3 and glyph(frames[0])[1]==glyph(template)[1],'retained result and fresh input')
    x0,x1,y0,y1=920,1010,1320,1432
    changes=[]
    for which in [1,3]:
        original,current=frames[0],frames[which]
        changes.append(0)
        for y in range(2400):
            lo,hi=1080*y,1080*(y+1)
            if original[lo:hi]==current[lo:hi]:continue
            check(y0<=y<y1 and original[lo:lo+x0]==current[lo:lo+x0] and original[lo+x1:hi]==current[lo+x1:hi],'unrelated region changed')
            changes[-1]+=sum(a!=b for a,b in zip(original[lo+x0:lo+x1],current[lo+x0:lo+x1]))
        check(500<=changes[-1]<2400,'edit size')
    return changes
def segment(s,n,focus,seeded):
    exact(s,'isolation=calculation|cpu=0|net=lo|home=temporary|host_display=absent|audio_nodes=0|input_nodes=0',
          '/usr/bin/jolla-calculator: OK','/usr/share/jolla-calculator/calculator.qml: OK',
          '/usr/share/jolla-calculator/pages/CalculatorPage.qml: OK','/usr/lib64/qt5/qml/Sailfish/Calculator/libsailfishcalculatorplugin.so: OK',
          'app_identity=stock-calculator|usr=ro|home=empty|renderer=private|bus=separate','/usr/libexec/dconf-service: OK',
          'isolated_preferences=ready|ui_ratio=2.0','private_keyboard=ready|layout=us|scope=socketpair',
          'first=private|size=1080x2400|stride=4352|format=0','roles=transient:3|fullscreen:1','settings_scope=temporary|prefs_errors=0')
    check(s.splitlines().count('role=transient')==3,'cover role')
    check(s.count('private_hint_count=1|initial=empty|home=tmpfs')==int(seeded),'settings')
    keys=KEYS[n]+([6,14,7,14] if focus else [])
    actual=re.findall(r'^private_key=(\d+)\|step=(\d+)\|frames_before=(\d+)$',s,re.M)
    check([int(a) for a,b,c in actual]==keys and [int(b) for a,b,c in actual]==list(range(len(keys))),'input sequence')
    samples=re.findall(r'^sample=(\d+)\|frame=(\d+)\|size=1080x2400\|mapped=63\|pid=(\d+)$',s,re.M)
    check(len(samples)==(5 if n<2 else 3) and [int(x[0]) for x in samples]==list(range(len(samples))),'renderer or snapshot')
    pid=once(s,r'^child=([1-9]\d*)\|signal=15\|exit=-1\|finished=1$')
    check({p for _,_,p in samples}=={pid},'changed client')
    start=4 if focus else 0
    for i,(_,_,before) in enumerate(actual[start:]):
        check(int(samples[i][1])<=int(before)<int(samples[i+1][1]),'missing post-key frame')
    pattern=r'^calc_trial=(\d+)\|frames=(\d+)\|releases=(\d+)\|callbacks=(\d+)\|steps=(\d+)\|changed_steps=(\d+)\|damage=(\d+)\|damage_buffer=0\|bound=3$'
    trial_id,frames,released,callbacks,steps,changed,damage=map(int,once(s,pattern))
    check(trial_id==n and frames==int(samples[-1][1]) and released==callbacks==damage>frames>=3 and steps==len(keys)
          and changed==len(samples)-1,'release/step evidence')
    stats=dict(input_case=n,frames=frames,releases=released,updates=changed,key_count=len(keys),pid=int(pid))
    if focus:
        events=re.findall(r'^focus=([01])\|time_ms=(\d+)\|pid=(\d+)\|ticks=(\d+)\|frames=(\d+)\|cover=(\d+)$',s,re.M)
        check(''.join(x[0] for x in events)=='10101','focus order')
        who,tick,count=once(s,r'^focus_path=complete\|cycles=2\|pid=(\d+)\|ticks=([1-9]\d*)\|map=63\|cover_frames=(\d+)$')
        check(who==pid and {(x[2],x[3]) for x in events}=={(who,tick)},'relaunch')
        times=[int(x[1]) for x in events]
        check(all(a<b for a,b in zip(times,times[1:])) and 650<=times[2]-times[1]<1300 and
              650<=times[4]-times[3]<1300,'cycle timestamps')
        obs=re.findall(r'^cover=([0-4])\|frames=(\d+)\|bright=(\d+)\|opaque=(\d+)\|fractional=(\d+)$',s,re.M)
        check([v[0] for v in obs]==list('01234') and all(int(v[2])>700 and int(v[3])>0 and int(v[4])>0 for v in obs),'Cover alpha')
        c=[int(v[1]) for v in obs]
        check(c[0]<=c[1]<c[2]<=c[3]<c[4]==int(count)==released-frames,'Cover update sequence')
        check(len(set(x[2:] for x in obs))==1,'cover brightness and alpha retention')
        stats.update(start_ticks=int(tick),focus_returns=2,cover_frames=int(count),opaque=int(obs[0][3]),fractional=int(obs[0][4]),bright=int(obs[0][2]))
    return stats
def application(t,modes,focus,seeded):
    r=trace(t,'calculator',modes)
    exact(t,'program=jolla-calculator|private=1')
    check('QML' not in t and 'ServiceUnknown' not in t and 'error:' not in t,'app error')
    parts=[]
    for job in modes:
        section,t=t.split('test=pkg-'+job+'|rc=0\n')
        parts.append(segment(section,int(job),focus,seeded))
    r.update(cases=parts)
    return r
def failures(d):
    raw=read(d/'calc1/suite.log',REC[0])
    exact(raw,'listener function for opcode 4 of wl_shell_surface is NULL','test=pkg-0|rc=134',
          'cleanup=34|instance_present=no|bl_power=4','rollback_package=pass|headers=795|production=unchanged',
          'phone_probe_exit=34|case=calculator')
    first=read(d/'calc-first-post-20261219-110404.log','0373e76d3c5efa18b55ab5b680b0c8507033c60682b179e2aab77969127e46bc')
    exact(first,'private_paths=0|private_server=absent|private_mounts=0','lipstick=14607|start=4401|socket=27:5340',
          'retained_ahb=282|kernel_dumps=0','failed=0','boot='+BOOT,'end='+BOOT)
    early=read(d/'calc2/suite.log',REC[1])
    check('dconf-WARNING' in early and 'ServiceUnknown' in early and 'trace_loss=0' in early,'setup limitation')
    exact(early,'cleanup=0|instance_present=no|bl_power=4','rollback_package=pass|headers=795|production=unchanged')
def calculate(d):
    failures(d)
    cmd,payload,recipe_text=calc['params_for'](d)
    for i,role,pin,manifest_pin,src in [(2,EXE,'da5e535d2f136331471f39a824acf0987b7752b065c5c0738d3a53c911e210ba',
        'bd6a5efeef050d10d8bfa4b8d5b6f8f194a52ef38ea3351970c0c73c698f0a92',payload),
        (3,FOCUS_EXE,'25d518c61b40dda9e277f2595c1cac8687cb4bd7ac2781b400d5b9ce3d7d8732',
        '64c55c902a45d35ed37b4a43ccdbe2c5d5aac8021e9df8d08f8e2cdc907b0b6e',calc['focus_source'](d,payload))]:
        sub=d/f'calc-build{i}'
        pins=compiled(sub,'calc-server',role,pin,manifest_pin,'calc-server')
        check((sub/'compile.sh').read_text()==recipe_text and (sub/'calculator.c').read_bytes()==src,'generated server')
        check(all(pins[key]==h for key,(path,h) in cmd.items()),'headers')
    programs=[];glyphs=[];returns=[];negative=0
    reference=None
    for i,modes in [(3,'0 1 2 3'),(4,'0 1 2 3'),(5,'0'),(6,'0 1')]:
        f=d/f'calc{i}';rate(f)
        focus=i>=5
        body,items=assemble(d,modes,folder=f,focus=focus)
        check((f/'suite.sh').read_text()==body and manifest(items)==(f/'SHA256SUMS').read_bytes(),'trial recipe')
        if i in (5,6):
            for key in ['app.sh','private-view.sh']:check((f/key).read_bytes()==(here/key).read_bytes(),key)
        s=read(f/'suite.log',REC[i-1])
        result=application(s,modes.split(),focus,i==4)
        programs.append(result)
        check(s.count('isolated_frame=')==(10*len(modes.split()) if focus else 16),'frame count')
        full=[]
        for case in result['cases']:
            n=case['input_case']
            seq=[pgm(f,n,k) for k in range(5 if n<2 else 3)]
            check(len(set(seq))>=3,'frozen')
            if not focus:full.append(seq[-1]);continue
            changed=compare_keys(seq,reference[n])
            views=[cover(f,n,k) for k in range(5)]
            check(len(set(views))==1 and sum(v>190 for v in views[0])==case['bright'],'Cover mismatch')
            returns.append(dict(result=n+3,cover_sha256=sha256(views[0]),input_changes=changed,start_ticks=case['start_ticks']))
        if not focus:
            glyphs.append(compare_glyphs(full))
            if reference is not None:
                check(all(glyph(a)[1]==glyph(b)[1] for a,b in zip(full,reference)),'second run')
            reference=full
            for bad in [[full[1],full[0],*full[2:]],[full[0]]*4]:
                try:compare_glyphs(bad)
                except ValueError:negative+=1
                else:raise ValueError('accepted wrong or repeated digit')
        else:
            # Verify mutations of this interval, not just a digest change.
            section=s.split('test=pkg-0|rc=0\n')[0]
            for token in ('focus=0','focus_path=complete','map=63','ticks=','cover=0','fractional=','|steps=8',
                     'private_key=14','private_key=6','mapped=63','first=private','prefs_errors=0','role=transient',
                     'host_display=absent','audio_nodes=0','finished=1','damage_buffer=0','callbacks='):
                check(token in section,token)
                try:segment(section.replace(token,'REMOVED',1),0,True,False)
                except (ValueError,KeyError):negative+=1
                else:raise ValueError('accepted missing '+token)
    check(returns[0]['cover_sha256']==returns[1]['cover_sha256']!=returns[2]['cover_sha256'],'Cover controls')
    check(len({item['start_ticks'] for item in returns})==3,'distinct jobs')
    all_cases=[case for r in programs for case in r['cases']]
    totals=Counter()
    for r in programs:
        for phase in r['phases'].values():totals.update(phase)
    return dict(boot=BOOT,application='jolla-calculator-1.0.14-1.9.4.jolla.aarch64',trials=programs,verified_processes=len(all_cases),
        private_focus_returns=sum(x.get('focus_returns',0) for x in all_cases),cover_observations=returns,comparisons=glyphs,
        submitted=totals['submitted'],irq=totals['irq'],ahb=totals['ahb'],rejections=negative,
        main_frames=sum(x['frames'] for x in all_cases),releases=sum(x['releases'] for x in all_cases),excluded_attempts=2,
        cleanup='SIGTERM on private child after observations',live_window=False,sailjail_launch=False,real_switcher_tested=False,
        production_state=before_after(d),release_accepted=False)
if __name__=='__main__':print(json.dumps(calculate(Path(sys.argv[1]).resolve()),indent=2,sort_keys=True))
