"""Check the header set, rollback and installed-payload evidence without SSH."""
from db import *
def audit(s,data):
    initial=re.findall(r'^boot=([^|]+)\|android=(\d+)$',s,re.M)
    need(initial==[(OBSERVED,'1445')]*2,'live boot')
    proc=re.findall(r'^process=(\S+)\|pid=(\d+)\|start=(\d+)$',s,re.M)
    need(len(proc)==14 and proc[:7]==proc[7:] and len(set(proc))==7,'process identity')
    need(s.splitlines().count('4907293030c8599092fbda46abd3127798b197aecf40dcdca81e562a0b6887b3  -')==2,'package identity')
    tag,=re.findall(r'^run=(mbl-rpm9[.]\w{8})$',s,re.M)
    def once(line):
        need(s.splitlines().count(line)==1,line)
    once('scope=private|jobs=1|cpu=0|nice=19|net=lo|tmpfs=768|hooks=off')
    once('SHA256SUMS: OK')
    once('seed=verified|app_header_included=0|developer=official|support=4|hybris=6')
    once('verified=50|files=83|modules=1393|triggered=0')
    once('release_guard=0|profile=9|files=86|links=15')
    once('missing_hold=refused|code=12|target_programs_started=0')
    once('profile_undo=verified|base_unmodified=1|overlay=removed')
    once('rollback=verified|restored_headers=753|hybris=6|init_policy=absent|hardware_reboot=0')
    need(re.search(r'^cleanup=0\|panel=4\|temp=\d+\nsailfish_test=ready\|run='+re.escape(tag)+r'\|scope=rpm-tmpfs\|live_changes=0\nphone_exit=0\n\Z',s,re.M),'cleanup')
    steps=re.findall(r'^point=(\w+)\|rows=(\d+)\|sha=(\w+)$',s,re.M)
    need([key for key,n,h in steps]==['live','stripped','baseline','trial','trial','baseline'],'order')
    for key,n,h in steps:
        raw=data[key+'.tsv']
        need(int(n)==len(raw.splitlines()) and sha(raw)==h,key+' count or digest')
    stats=re.findall(r'^budget=(\w+)\|temp=(\d+)\|available=(\d+)\|used=(\d+)$',s,re.M)
    need([k for k,*_ in stats]==['start','inputs','baseline','ready','candidate','rollback','final'],'resource monitoring')
    t=max(int(v) for k,v,a,b in stats);free=min(int(a) for k,v,a,b in stats);used=max(int(b) for k,v,a,b in stats)
    need(t<355 and free>5000000 and used<725000,'safety margin')
    return dict(run=tag,stable_processes=7,peak_dc=t,minimum_available_kib=free,maximum_tmpfs_kib=used)

def assess(folder):
    cmd,rpms,data=recipe(folder)
    final=checked(folder/'db-final-20261219-161147.log','386bfa572ba0efd04658ee788c9df743fc37b46bea243744cb588e6a3b2667c5').decode()
    need(final.endswith('db_tmpfs=absent|db_paths=absent\n') and final.count('.ko: OK')==6 and
         'audio11=preserved|top_legacy=Y|tdm_endpoint=2|pulse=14539|lipstick=14607' in final,'final cleanup')
    need('observed_os_packages=4907293030c8599092fbda46abd3127798b197aecf40dcdca81e562a0b6887b3' in final and
         'boot_end='+OBSERVED in final,'production inventory')
    def proof(name,expected,hash_manifest):
        stage=folder/name
        s=checked(stage/'run.log',expected).decode()
        for k in ('control.sha256','remove.names','erase.names','verify.names','stage-test'):
            need((stage/k).read_bytes()==data[k],k)
        stage_script=(stage/'stage.sh').read_bytes()
        items=checked(stage/'SHA256SUMS',hash_manifest)
        need(items==data['SHA256SUMS'].replace(sha(data['stage.sh']).encode()+b'  stage.sh',sha(stage_script).encode()+b'  stage.sh'),'inputs')
        need(sha(items)+'  SHA256SUMS' in (stage/'invoke.sh').read_text(),'runner')
        receipt=json.loads((stage/'transfer.json').read_bytes())
        need(receipt['limit']==1048576 and 100000000<receipt['bytes']<102000000 and
             receipt['bytes']/receipt['seconds']<1048576,'bounded transfer')
        need(s.count('warning: seed/glibc.rpm: Header V3 RSA/SHA256 Signature, key ID 47394f23: NOKEY')==s.count('warning:')==2,'RPM diagnostic')
        state=audit(s,data)
        state['transfer']=receipt
        return state,s
    failed=checked(folder/'rpm1/run.log','9fadab3144c4da13eeb65d71fd8bfd93c502bc7ea2d636efc2877ef27adb6e74')
    need(b'realpath: -m: No such file or directory' in failed and failed.endswith(b'phone_exit=1\n'),'failure retained')
    first,s=proof('rpm2','25d754fe16c77a600a48cbc5110b3129b2dc857ff6626b391123c5edb647867a','908ccdf6bdb00df1cff11560cf56c7778400970201f44e2be4815fb5b1abe7da')
    checked(folder/'rpm2/invoke.sh','fb592a00001707010ac937a207d5c4f8800ffaca908a9fade8c282fcce2eabb0')
    second,t=proof('rpm3','a239b74e8aa9dc7d47b882b121c3e9cb54eaae8b1ba60f76f095e69ded0e5ee9',sha(data['SHA256SUMS']))
    need(first['run']!=second['run'] and (folder/'rpm3/invoke.sh').read_text()==cmd,'distinct approved recipe')
    need((folder/'rpm3/stage.sh').read_bytes()==data['stage.sh'],'staging')
    rows=re.findall(r'^payload=(before|after)\|entries=(\d+)\|data=([a-f0-9]{64})\|meta=([a-f0-9]{64})$',t,re.M)
    need(len(rows)==2 and [x[0] for x in rows]==['before','after'] and rows[0][1:]==rows[1][1:] and int(rows[0][1])>=780,'payload rollback')
    count=0
    for sample in (s,t):
        for tag in ('process=lipstick','point=trial','point=baseline','point=stripped','boot='+OBSERVED,'release_guard=0',
                    'headers=753','hybris=6','cleanup=0','phone_exit=0','scope=private','missing_hold=refused',
                    'base_unmodified=1','developer=official','verified=50','modules=1393','app_header_included=0','SHA256SUMS: OK'):
            need(tag in sample,tag)
            try:audit(sample.replace(tag,'X',1),data)
            except ValueError:count+=1
            else:raise ValueError('spoiled acceptance '+tag)
    return dict(boot=OBSERVED,executions=[first,second],headers_live=795,headers_stripped=753,
        headers_baseline=753,headers_trial=797,package_changes=50,removed_records=42,
        hybris_downgrades=6,rollback_headers=753,verified_controls=86,controlled_links=15,
        modules_counted=1393,reverted_entries=int(rows[0][1]),reverted_data=rows[0][2],reverted_meta=rows[0][3],
        installed_sha=sha(data['trial.tsv']),negative_receipts=count,old_rpm_key_missing='47394f23',
        scriptlets='disabled',triggers=False,production_changes=False,device_booted=False,
        installed_all_payloads=False,release_accepted=False)
if __name__=='__main__':
    print(json.dumps(assess(Path(sys.argv[1]).absolute()),indent=2,sort_keys=True))
