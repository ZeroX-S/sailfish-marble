#!/usr/bin/env python3
"""A third offline overlay. Preserve V2, change four measured auto-starts."""
import io,tarfile,json,os,re,subprocess,sys
from pathlib import Path
from candidate import (derive,verify_graph,inert_comment,split_sections,VENDOR,BASE,HEALTH,POST,
                       service_map,need,sha,BOOT,here)
from stage import make
from predicates import select,inventory,evaluate
from analyze import exact
from audit import impact
TARGETS={
 'dpmQmiMgr.rc':('start','dpmQmiMgr'),
 'qmipriod.rc':('start','vendor.qmipriod'),
 'vendor.dpmd.rc':('start','vendor.dpmd'),
 'ims_rtp_daemon.rc':('restart','vendor.ims_rtp_daemon')}
def selectors(d):
    cmd,keys,initial,prior=inventory(d)
    need(cmd==(d/'selectors.sh').read_text(),'selector script')
    raw=(d/'init-selectors-20261219-090404.log').read_bytes()
    need(sha(raw)=='2386624fa72fb42c12309afb9b73de6a1d7ee4b8337be5e78e229b9fb184aa94','two snapshots')
    results=[evaluate(data,keys,raw.decode()) for data in (initial,prior)]
    need(json.loads((d/'selectors.json').read_text())==dict(before=len(initial),after=len(prior),filters=len(keys),snapshots=2,
         matches_before=results[0],matches_after=results[1],static_only=True),'old map')
    radio=(d/'radio-owners-20261219-090439.log').read_bytes()
    need(sha(radio)=='4fb8fbde37f4a092c0b9b8a8ae08cd0802c2e7e5a1865c5fbe8847340585bcae','owner capture')
    exact(radio.decode(),'boot='+BOOT+'|lxc=1445','end='+BOOT+'|lxc=1445',
          'process=ims_rtp_daemon|count=1','process=dpmQmiMgr|count=0','process=qmipriod|count=0',
          'process=vendor.dpmd|count=0','process=qcrilNrd|count=2','process=netmgrd|count=1',
          'binary=/vendor/bin/ims_rtp_daemon|uid=1001|start=4247',
          *['init_owner='+name+'|' for key,name in TARGETS.values()])
    return keys,raw.decode(),results
def transform(d):
    old,v2,_=derive(d)
    need(len(v2)==37,'base policy')
    new=dict(v2)
    keys,s,known=selectors(d)
    for f,(verb,name) in TARGETS.items():
        path=VENDOR+f
        need(path not in v2 and sum(row['target']==name for row in known[1])==1,name)
        out=[];hits=0
        for h,section in split_sections(old[path]):
            rows=[ln.strip() for ln in section.splitlines()[1:] if ln.strip() and not ln.lstrip().startswith('#')]
            if h and h[0]=='on' and h[1].startswith('property:') and rows==[verb+' '+name]:
                section=inert_comment(section,'separate radio and IMS startup on the native host')
                hits+=1
            out.append(section)
        need(hits==1,path)
        new[path]=''.join(out).encode()
    verify_graph(d,old,new)
    prev,_=service_map(old|v2)
    current,_=service_map(old|new)
    need(current==prev,'declarations changed')
    effective=evaluate(select(old|new),keys,s)
    expected=[item for item in known[1] if item['target'] not in {x[1] for x in TARGETS.values()}]
    need(effective==expected and len(effective)==8,'unexpected effective start')
    need(all(x['origin'].startswith('system/') for x in effective),'remaining vendor property start')
    graph=impact(d,old,new)
    need(graph['reached_from_known_paths']==[],'new startup')
    return old,new,dict(boot=BOOT,version=3,conditions=len(keys),property_snapshots=2,
      matching_actions=[len(x) for x in known]+[len(effective)],remaining_matches=effective,
      targeted_requests=list(TARGETS),declarations_identical=True,simulated_only=True,
      additional_properties=graph['other_properties'],activated=False)
def inputs(d):
    old,new,detail=transform(d)
    source,initial=make(d)
    keys=sorted(new)
    need(len(keys)==41 and set(initial['targets'])<=new.keys(),'policy count')
    data={k:new[k] for k in keys}
    data['inventory.sha256']=source['inventory.sha256']
    for label,values in [('source',old),('candidate',new)]:
        data[label+'.sha256']=''.join(sha(values[k])+'  '+k+'\n' for k in keys).encode()
    data['scope.conf']=''.join(f'lxc.mount.entry = {BASE}/{k} {k} none bind,ro 0 0\n' for k in keys).encode()
    records={k:{'source':sha(old[k]),'candidate':sha(new[k])} for k in keys}
    detail['files']=records
    return data,detail
def test(d):
    data,summary=inputs(d)
    folder=d/'radio-candidate'
    need(json.loads((folder/'plan.json').read_text())==summary,'saved plan')
    for k,b in data.items():need((folder/k).read_bytes()==b,k)
    check=(here/'mounts.sh').read_text()
    need(len(re.findall(r'\b37\b',check))==7,'trial count fields')
    check=re.sub(r'\b37\b','41',check)
    at=check.index("echo 'checked=41")
    check=check[:at]+'''for name in dpmQmiMgr.rc qmipriod.rc vendor.dpmd.rc ims_rtp_daemon.rc;do
 if grep -Eq '^[[:space:]]*(start|restart) ' "$root/vendor/etc/init/$name";then exit 47;fi
 grep -Eq '^service ' "$root/vendor/etc/init/$name"
done
echo 'telecom=verified|declarations=4|property_starts=0'
'''+check[at:]
    data['test.sh']=check.encode()
    data['SHA256SUMS']=''.join(sha(b)+'  '+k+'\n' for k,b in sorted(data.items())).encode()
    buf=io.BytesIO()
    with tarfile.open(fileobj=buf,mode='w',format=tarfile.USTAR_FORMAT) as t:
        for k,blob in sorted(data.items()):
            info=tarfile.TarInfo(k);info.mode=0o600;info.size=len(blob);t.addfile(info,io.BytesIO(blob))
    body=buf.getvalue()
    need(len(body)<210000,'packet size')
    script=(here/'mount-wrapper.sh').read_text().replace('ARCHIVE_SHA',sha(body))
    for text in (script,check):subprocess.run(['sh','-n'],input=text,text=True,timeout=3,check=True)
    return body,script
if __name__=='__main__':
    os.umask(0o077)
    d=Path(sys.argv[1]).resolve()
    need(d.name=='init-handoff-20261219' and os.getuid()!=0 and sys.argv[2:]==['--prepare'],'use --prepare')
    data,summary=inputs(d)
    out=d/'radio-candidate';out.mkdir(mode=0o700)
    for k,blob in data.items():
        p=out/k;p.parent.mkdir(exist_ok=True,parents=True)
        with p.open('xb') as dest:dest.write(blob)
    (out/'plan.json').write_text(json.dumps(summary,indent=2,sort_keys=True)+'\n')
    raw,script=test(d)
    for ext,payload in [('tar',raw),('sh',script.encode())]:
        with (d/('policy2.'+ext)).open('xb') as f:f.write(payload)
    print('staged',len(summary['files']),summary['matching_actions'],sha(raw),len(raw))
