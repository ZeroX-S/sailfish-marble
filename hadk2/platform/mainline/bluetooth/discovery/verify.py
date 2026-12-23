"""Replay a real SFOS Bluetooth discovery test without printing remote identities."""
from prepare import *
BOOT='717ffe79-92d6-44ea-80ed-e52a7fd3abc7'
EXPECTED='3ce93aee0b7116a56d90a830982937a2e79becea27d8f8797d9ad9524dc2e50e'
def single(s,expr):
    hits=re.findall('^'+expr+'$',s,re.M)
    need(len(hits)==1,expr)
    return hits[0]
def exactly(s,*keys):
    for k in keys:need(s.splitlines().count(k)==1,k)
def confirm(s,mode):
    need(not re.search(r'(?:[0-9a-fA-F]{2}:){5}[0-9a-fA-F]{2}|/dev_[0-9A-F_]+|[.](?:Name|Alias|Address)=',s),'identifier disclosure')
    client,start=map(int,single(s,r'qt=(\d+)\|start=(\d+)'))
    need(client>1 and start>0,'user process')
    name,digest=single(s,r'run=(mbl-bt[.]\w+)\|uid=100000\|package=(\w{64})')
    exactly(s,'start='+mode+'|powered=0|soft=1|hard=0|visible=0|pairable=0|connected=0|devices=0',
      'module=/usr/lib64/libKF5BluezQt.so.5.112.0','module=/usr/lib64/libconnman-qt5.so.1.4.27',
      'module=/usr/lib64/qt5/qml/Connman/libConnmanQtDeclarative.so','module=/usr/lib64/qt5/qml/org/kde/bluezqt/libbluezqtextensionplugin.so',
      'module=/usr/lib64/qt5/plugins/platforms/libqminimal.so','qml_errors=0','scene_exit=0',
      'safety=final|pairable=b false|visible=b false|hard=0',
      'restored=0|soft=1|powered=b false|discovering=b false|device_objects=0|in_use=0',
      'cleanup=0|end='+BOOT+'|screen=4')
    tag=single(s,r'phone_probe_exit=0\|log=marble-bt-(\w+)-\d{8}-\d{6}.log')
    owners=re.findall(r'^(?:boot|owner|unit|wifi)=.+$',s,re.M)
    need(len(owners)==26 and owners[:13]==owners[13:] and owners[0]=='boot='+BOOT+'|container=1445'
        and owners[1:3]==['owner=bluetoothd|pid=4698|start=1981','owner=bluebinder|pid=3534|start=1869']
        and owners[12]=='wifi=1|radio=0|failed=0','services')
    rows=re.findall(r'^qml: bt_test=(\w+)\|tick=(\d+)\|available=1\|connman=([01])\|adapter=([01])\|powered=([01])\|discovering=([01])\|nearby=(\d+)\|paired=0$',s,re.M)
    need(len(rows)==s.count('qml: bt_test='),'Qt states')
    result=dict(run=name,client=client,tick_start=start,bundle=digest,file=tag,mode=mode)
    if mode=='inspect':
        need(rows==[('idle','7','0','0','0','0','0')] and 'watch=' not in s,'inspect')
        return result
    tail=['stop','disable','complete'] if mode=='discovery' else ['leaving']
    need([r[0] for r in rows]==['enable','start','scanning']+['sample']*6+tail,'Qt lifetime')
    seen=[]
    for key,tick,tech,adapter,power,busy,n in rows:
        active=key not in ('enable','complete')
        scanning=key in ('scanning','sample','stop','leaving')
        need(tech==adapter==power==str(int(active)) and busy==str(int(scanning)),'Qt and ConnMan state')
        if key in ('enable','start','complete'):need(int(n)==0,'preexisting device')
        if key=='sample':seen.append((int(tick),int(n)))
    need(all(y[0]-x[0]==5 for x,y in zip(seen,seen[1:])) and all(n>0 for _,n in seen),'six fresh model observations')
    obs=re.findall(r'^watch=(\d+)\|t=([0-9.]+)\|pid=(\d+)\|connman=(on|off)\|powered=b (true|false)\|discovering=b (true|false)\|visible=b false\|pairable=b (true|false)\|soft=([01])\|hard=0\|devices=(\d+)\|rssi=(\d+)\|protected=0\|network=1\|wifi=1$',s,re.M)
    need(len(obs)==s.count('watch=') and [int(row[0]) for row in obs]==list(range(1,len(obs)+1)),'wireless status')
    times=[];devices=[];indices=[]
    for i,t,pid,tech,power,scan,pair,soft,n,r in obs:
        need(int(pid)==client and int(n)>=int(r) and float(t)*100>start,'session identity')
        if scan=='false':continue
        need((tech,power,pair,soft)==('on','true','false','0'),'scanning without power or pairing guard')
        indices.append(int(i))
        if int(r)>0:times.append(float(t));devices.append(int(n))
    need(len(times)>=7 and len(times)==int(single(s,r'qualified=(\d+)')) and times[-1]-times[0]>4 and
         all(0<y-x<1.6 for x,y in zip(times,times[1:])),'no sustained Device1 RSSI')
    need(indices==list(range(indices[0],indices[-1]+1)) and max(devices)==max(n for _,n in seen),'model and D-Bus count')
    if mode=='release':
        exactly(s,'client_left=1|powered=b true|discovering=b false','releasing=connman|other_sessions=0|peers_in_use=0')
        need('bt_test=stop|' not in s and s.index('scene_exit=0')<s.index('client_left=1')<s.index('releasing='),'client exit')
    else:
        need('releasing=' not in s and 'client_left=' not in s and
             any(r[3:6]==('on','true','false') for r in obs[indices[-1]:]) and obs[-1][3:6]==('off','false','false'),'explicit stop')
    result.update(qt_peak=max(n for _,n in seen),device_objects_peak=max(devices),rssi_windows=len(times),
                  witnessed_seconds=round(times[-1]-times[0],3),radio_restored=True,paired=0,connected=0)
    return result
def verify(d):
    start=(d/'start.log').read_text()
    end=(d/'end.log').read_text()
    # The first package lookup used a Debian name. Match the actual installed
    # glib2 header from the package inventory instead.
    head=single((d/'view.log').read_text(),r'pkg=(glib2-\S+)')
    first=start.replace('package libglib-2.0-0 is not installed','header='+head)
    stable=lambda s:re.sub(r'(?:temp|mem_kib)=\d+','sample',s)
    need(stable(first)==stable(end.split('fingerprint=')[0]),'endpoints')
    exactly(end,'fingerprint='+EXPECTED,'remaining=0','rfkill=bluetooth|soft=1|hard=0','bluez=Pairable|b false',
        'bluez=Powered|b false','bluez=Discoverable|b false','bluez=Discovering|b false',
        'adapters=1|device_objects=0','audio11=preserved|top_legacy=Y|tdm_endpoint=2|pulse=14539|lipstick=14607')
    need(end.count('.ko: OK\n')==6,'sound package')
    exactly((d/'qml-src.log').read_text(),'control=/run/marble-halium/binderfs/hwbinder','control=/dev/vhci',
        '        path: Connman.bluetoothTechnologyPath','    filters: BluezQt.DevicesModelPrivate.UnpairedDevices')
    bad=(d/'discovery1.log').read_text()
    need('cleanup=61|' in bad and 'bluez=Pairable|b true' in (d/'check1.log').read_text(),'failed restoration')
    exactly((d/'restore1.log').read_text(),'restored_pairable=0|end='+BOOT+'|screen=4|powered=0')
    out=[];neg=0
    for label,mode in [('inspect7','inspect'),('discovery2','discovery'),('release1','release'),('discovery3','discovery')]:
        blob,script=render(d,mode)
        need(blob==(d/(label+'.tar')).read_bytes() and script==(d/(label+'.sh')).read_text(),'recipe')
        text=(d/(label+'.log')).read_text()
        run=confirm(text,mode)
        need(run['bundle']==sha(blob) and run['file']==label,'bundle')
        out.append(run)
        if mode=='inspect':continue
        for token in ['owner=bluebinder','|protected=0','|rssi=','|wifi=1','|hard=0','bt_test=sample','|paired=0',
                      'scene_exit=0','qml_errors=0','|pairable=b false','qualified=','|nearby=','|powered=b true',
                      'qt=','cleanup=0','module=/usr/lib64/libKF5BluezQt','bt_test=leaving' if mode=='release' else 'bt_test=stop']:
            need(token in text,token)
            try:confirm(text.replace(token,'invalid=',1),mode)
            except (ValueError,IndexError):neg+=1
            else:raise ValueError('accepted '+token)
    need(len({x['run'] for x in out})==len({x['client'] for x in out})==4 and all(x['tick_start']<y['tick_start'] for x,y in zip(out,out[1:])),'distinct runs')
    return dict(boot=BOOT,feature='BT-01',discovery_passed=True,tests=out,negative_checks=neg,first_cleanup_failed=True,
              final_powered=False,final_pairable=False,rfkill_soft=1,desktop_restarted=False,audio_candidate=11,
              pairing_verified=False,obex_verified=False,audio_tested=False,release_approved=False)
if __name__=='__main__':
    print(json.dumps(verify(Path(sys.argv[1]).resolve()),sort_keys=True,indent=2))
