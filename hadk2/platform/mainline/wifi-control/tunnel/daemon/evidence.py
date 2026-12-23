"""Recompute every build input and validate matched handset logs without network access."""
import os,sys,hashlib,re,json
from pathlib import Path
from exercise import (HERE,PARENT,raw,sha,need,TARGETS,artifacts,inputs)
from native import make_sources,split,build
from verify import continuity,exact,one,HOST,BOOT,MODULES
def verify_build(directory):
    candidates=[]
    tools,source,rec=make_sources(directory)
    package_hash={k:build.digest(f) for k,f in tools.items()}
    units=split(rec)
    groups=json.loads(raw(directory/BUILD/'groups.json'))
    for i,tag in enumerate(groups+[BUILD]):
        root=directory/tag
        report=raw(root/'build.log').decode()
        size,duration=one(raw(root/'transfer.log').decode(),r'archive_bytes=(\d+)\|seconds=([.0-9]+)\|rate_limit=1048576')
        need(int(size)<=float(duration)*1048576+8192 and int(size)<81000000,'pacing')
        exact(report,'input_archive=verified','boot='+BOOT,'end='+BOOT,'production_pid=5874','final_pid=5874',
            'private_build_cleaned=yes|rc=0','isolation=tmpfs|jobs=1|cpu=0|delay=1|caps=0|memory_kib=205000|network=lo',
            '13.5.0','exit=0')
        t0,t1=map(int,[one(report,'before_temp=(\\d+)'),one(report,'after_temp=(\\d+)')])
        need(100<t0<350 and 100<t1<350,'temperature')
        warnings=re.findall('^.*warning:.*$',report,re.M)
        need(all('Deprecated pre-processor symbol' in w and 'G_ADD_PRIVATE' in w for w in warnings),'new warning')
        parts={**package_hash,'inside.sh':sha(raw(root/'inside.sh')),'compile.sh':sha(raw(root/'compile.sh'))}
        for f in (root/'source').rglob('*'):
            if f.is_dir():continue
            key=str(f.relative_to(root/'source'))
            if i<4 and key!='units':need(raw(f)==source[key],'source drift '+key)
            parts['source/'+key]=sha(raw(f))
        if i<4:
            files=[k[7:] for k in parts if k.startswith('source/')]
            need(set(files)=={'units'}|set(units[i])|{k for k in source if k.endswith('.h')},'group contents')
            need(raw(root/'source/units').decode().splitlines()==units[i],'input list')
        manifest=''.join(h+'  '+k+'\n' for k,h in sorted(parts.items())).encode()
        need(manifest==raw(root/'inputs.sha256') and sha(manifest).encode() in raw(root/'invoke.sh'),'input check')
        candidates.append(dict(id=tag,start_temp=t0,end_temp=t1,units=len(re.findall(r'^compile=',report,re.M)),
            warnings=len(warnings),input=sha(manifest),log=sha(report.encode())))
    return dict(version='1.40+git44-1.50.1.jolla',upstream=rec['commit'],sources=rec['matched_release_units'],
        plugins=rec['plugins'],header_packages=len(rec['headers']),transfer_limit=1048576,
        steps=candidates,mask_cases=260,route_patch=rec['route'],dns_patch=rec['dns'],
        ipv6_patch=sha(raw(HERE/'0003-connman-ipv6-link-prefix.patch')))
def exit_state(d):
    end=raw(d/'final.log').decode()
    need(end==raw(d.parent/'tunnel-20261220/next-readonly.log').decode(),'boot, packages, service or host change')
    exact(end,'headers=800|digest='+HOST,'module_set='+MODULES+'|loaded=138',
        'audio11=preserved|top_legacy=Y|tdm_endpoint=2|pulse=14539|lipstick=14607',
        'wifi=1|panel=4|taint=4612|failed=0','remaining=0|production_vpn_package=absent|end='+BOOT)
    need(end.count('.ko: OK\n')==6,'audio module identity')
    return end
def evidence_files(folder,cfg,packet,script,files):
    need(json.loads(raw(folder/'case.json'))==cfg and raw(folder/'payload.tar')==packet and
        raw(folder/'test.sh').decode()==script,'rebuild '+folder.name)
    for item,data in files.items():
        if item not in ['tools.rpm','connmand','route-view']:need(raw(folder/item)==data,item)
    return raw(folder/'run.log').decode()
BUILD='link2'
def sequence(s,pattern,wanted):
    need(re.findall('^'+pattern+'$',s,re.M)==wanted,pattern)
def trial(text,run,cfg,digest,binhash,final,stream=False):
    continuity(text,final)
    role=cfg['role']
    prefix=cfg['prefix']
    count=cfg['rounds']
    name,archive=one(text,r'run=(mbl-net[.]\w{8})\|mode=stack\|payload=(\w{64})')
    need(digest==archive and text.endswith('.log\n') and 'incomplete=' not in text,'packet or control')
    warnings=[s for s in text.splitlines() if re.search(r'warning:|critical:|unexpected_result|incomplete=|app_failure=',s,re.I)]
    need(warnings==['warning: tools.rpm: Header V3 RSA/SHA256 Signature, key ID 47394f23: NOKEY'],'unexpected diagnostic')
    log=one(text,r'phone_probe_exit=0\|log=([^/]+[.]log)')
    need('-'+run+'-' in log,'trial selection')
    exact(text,'namespace=private|pid=1|links=lo|physical_devices=0|root=tmpfs|home=empty',
       'peers=2|initial_links=1,1|underlay=veth|physical_links=0','connman=online|private_underlay=1|profile=static',
       'policy=ordinary_uid|manager_access=denied|secrets=0','before=idle|default_route=ethtrial',
       'resolver_state=base|base=1|vpn=0|other=0','builtin_excluded=0|plugin_ignored=0|device_plugins=0|registered=1',
       'reply_type=a(oa{sv})|connections=1','profile=found|id=local|key_output=none',
       'mark=initial|glib=0|table=0|v6=0|v4=0|host=0','inner=0|mode=stack','cleanup=0|mode=stack|end='+BOOT)
    manager=one(text,'manager_artifact='+role+r'\|sha='+binhash+r'\|path=tmpfs\|pid=(\d+)\|plugins=19\|injected_plugins=0')
    vpn=one(text,r'vpnd=(\d+)\|plugin=wireguard\|system_bus=private')
    dns=one(text,r'resolved=active\|uid=998\|pid=(\d+)\|stub=present')
    need(len({manager,vpn,dns})==3 and 'manager=unavailable' not in text,'private PIDs')
    sequence(text,r'base6=0\|manager_running=(\d+)',[manager]*(2+count))
    sequence(text,r'resolver_state=([^\n]*)',['base|base=1|vpn=0|other=0']+
        ['up|base=1|vpn=1|other=0','down|base=1|vpn=0|other=0']*count)
    sequence(text,r'resolved=(\w+)\|address=(\w+)\|exit=(\d+)',[('first','matched','0'),('absent','absent','2')]+
        [('inside','matched','0'),('recovered','matched','0'),('withdrawn','absent','2')]*count)
    need(text.count('resolver=127.0.0.53\n')==2+3*count,'resolver')
    sequence(text,r'round=(\d+)\|phase=(\w+)',[(str(n),k) for n in range(1,count+1) for k in ('start','end')])
    need(text.count('manager="State" s "online"\n')==2+count and
         text.count('"SplitRouting" b true\n')==2*count,'online / split')
    unique=set();out=[]
    for n in range(1,count+1):
        s=text.split(f'round={n}|phase=start\n')[1].split(f'round={n}|phase=end\n')[0]
        ident=one(s,'payload_sha=([a-f0-9]{64})')
        need(ident not in unique,'stale sample')
        unique.add(ident)
        exact(s,'state="State" s "ready"','client_address=198.18.45.2/24','path=wg0','handshake=1',
          'driver=wireguard|ports=ok|server_id=matched|client_id=matched|target=wg0|underlay=ethtrial',
          '2 packets transmitted, 2 packets received, 0% packet loss','dns=private|matched=1','dns_result=0',
          'app_fetch=ok|uid=100000|forced_route=0|forced_dns=0|bound=0|bytes=16384','body_equal=1|bytes=16384',
          'reverse=2 packets transmitted, 2 packets received, 0% packet loss','state="State" s "idle"',
          'path=ethtrial','disconnected=1|underlay_restore=1|wg_links=0',
          f'live=connmand,{manager}|vpnd={vpn}|resolved={dns}|private_link_down=1')
        marks=['state="State" s "ready"','path=wg0','handshake=1','resolver_state=up','resolved=inside','app_fetch=ok',
          'body_equal=1','reverse=2','mark=data','state="State" s "idle"','path=ethtrial','mark=closed','resolver_state=down',
          'resolved=withdrawn','disconnected=1']
        pos=[s.index(k) for k in marks]
        need(pos==sorted(pos),'lifecycle')
        down,up=map(int,one(s,r'down=(\d+)\|up=(\d+)'))
        rx,tx=map(int,one(s,r'peer_down=(\d+)\|peer_up=(\d+)'))
        need(rx==up>0 and tx==down>=(8421376 if stream else 32768),'both peers')
        warn=int(role=='route-only')
        err=int(bool(prefix) and role in ['route-only','dns-fixed'])
        for phase in ('linked','data','closed'):
            problems=warn if phase=='closed' else 0
            exact(s,f'mark={phase}|glib={problems}|table={problems}|v6={err}|v4=0|host=0')
        exact(s,f'conflict=0|critical={warn}|late6={err}')
        need(s.count('condition=g_hash_table_foreach: assertion')==warn,'GLib control')
        if prefix:
            mask='ffff:ffff:ffff:ffff::' if prefix==64 else 'ffff:ffff:ffff:ffff:ff80::'
            exact(s,'ipv6_present=1','ipv6_route=1','ipv6=2 packets transmitted, 2 packets received, 0% packet loss',
                'ifaddrs=wg0|local_match=1|p2p=1|peer=absent|mask='+mask)
            scope=int(role!='split-fixed')
            exact(s,f'scope6=split|foreign={scope}|adjacent={scope}|default={scope}')
            connected,metric,fallback=map(int,one(s,'prefix='+str(prefix)+r'\|connected=(\d+)\|metric1=(\d+)\|fallback=(\d+)'))
            need(connected>=1 and metric==1 and (fallback==0)==bool(err),'prefix')
            if scope:exact(s,'observed6=default|dev|wg0|metric|1024|pref|medium')
            else:
                guard,found=map(int,one(s,r'split_guard=(\d+)\|correct_prefix=(\d+)'))
                need(guard>=n and found>=n and not re.search('^observed6=',s,re.M),'gateway')
        else:
            exact(s,'scope6=off|global=absent')
            need('ifaddrs=wg0' not in s and 'ipv6=' not in s,'IPv4 only')
        if role=='split-fixed':exact(s,'split_kept=1|ethernet=ipv4|ipv6_default=0|stage=data')
        out.append(dict(trial=n,down=down,up=up,glib=warn,early_v6=err,unexpected_default=bool(prefix and role!='split-fixed'),
                     vpn_dns_removed=True,payload=ident,negative_lookups=1))
    return dict(trace=name,log=sha(text.encode()),artifact=binhash,packet=archive,scenario=cfg,
                restored_modules=13,host_unchanged=True,runs=out)
def check(d):
    from gateway import candidate
    from split import split_inputs
    end=exit_state(d)
    build_info=verify_build(d)
    targets=artifacts(d,BUILD)
    g='gateway2'
    fixed={**targets,'dual-fixed':candidate(d,g)}
    record=raw(d/g/'build.log').decode()
    exact(record,'original-dual: OK','target=split-fixed|plugins=19|exports=444|old_exports=444|libs=20|old_libs=20',
        'private_build_cleaned=yes|rc=0','exit=0','production_pid=5874','final_pid=5874')
    tests={};negative=0
    from transaction import create,PKG,RPM
    for number,role,prefix in [(3,'route-only',64),(4,'dns-fixed',64),(5,'dual-fixed',64),
                               (6,'split-fixed',64),(11,'split-fixed',73),(8,'split-fixed',0),(9,'split-fixed',64),(10,'split-fixed',64)]:
        status=role=='split-fixed';name='case'+str(number)
        cfg=dict(tag=g if status else BUILD,role=role,prefix=prefix,rounds=2 if status else 1)
        params=split_inputs(d,g,prefix,2,fixed) if status else inputs(d,targets,role,prefix,1)
        if number in (9,10):
            cfg['slot']='pack'+str(number-8)
            params=create(d,cfg['slot'],prefix,fixed)
        text=evidence_files(d/name,cfg,*params)
        packet=sha(params[0])
        executable=sha(fixed['dual-fixed'] if status else targets[role])
        def evaluate(s):
            if 'slot' in cfg:
                exact(s,'private_install='+PKG+'|old=800|new=801|unrelated=800|root=tmpfs|hosts=0',
                      'exec_source=verified_private_rpm|same_bytes=1',
                      'rollback=800|sha='+HOST+'|files=absent|active_hosts_unchanged=1|test_status=0')
                order=['private_install=','exec_source=','manager_artifact=','round=2|phase=end','inner=0|','rollback=800','released=veth']
                pos=[s.index(k) for k in order]
                need(sorted(pos)==pos,'transaction order')
            return trial(s,name,cfg,packet,executable,end)
        tests[name]=evaluate(text)
        markers=['module_set=','owner=311','wifi=1|bl=4','manager_artifact=','registered=1','peers=2','handshake=1',
            'round=1|phase=end','resolver_state=base','base=1|vpn=1','resolver_state=down','resolved=withdrawn',
            'app_fetch=ok','body_equal=1','peer_down=','server_id=matched','manager_access=denied','SplitRouting',
            'profile=found','reverse=2','private_link_down=1','mark=closed','mark=data','released=8021q',
            'critical=','cleanup=0|mode=stack','phone_probe_exit=0']
        if 'slot' in cfg:markers+=['private_install=','exec_source=','rollback=800']
        if prefix:markers+=['ipv6_present=1','ipv6_route=1','ipv6=2 packets','peer=absent','scope6=split','metric1=1']
        if status:markers+=['round=2|phase=start','split_kept=1']
        if status and prefix:markers+=['split_guard=','correct_prefix=','foreign=0','adjacent=0']
        for key in markers:
            need(key in text,key)
            try:evaluate(text.replace(key,'disabled-',1))
            except (ValueError,IndexError):negative+=1
            else:raise ValueError('failed to reject '+key)
    need(len({x['trace'] for x in tests.values()})==8 and len({r['payload'] for x in tests.values() for r in x['runs']})==13,'reused inputs')
    return dict(boot=BOOT,firmware='7.2.8',headers=800,audio=11,feature='WIFI-04',
       build=build_info,gateway_patch=sha(raw(HERE/'0004-connman-split-default.patch')),
       fixed_binary=sha(fixed['dual-fixed']),control_rebuilt=sha(targets['dual-fixed']),
       exports_checked=444,dependency_names=20,negative_checks=negative,isolated_tests=tests,
       fixed_sessions=5,fixed_cycles=10,temporary_install_cycles=2,rpm_sha256=RPM,
       missing_tool_key="47394f23",unexpected_default_fixed=True,warning_fixed=True,
       deployed=False,physical_transport_switched=False,external_vpn=False,global_tunnel=False,release_accepted=False)
if __name__=='__main__':
    os.umask(0o077)
    print(json.dumps(check(Path(sys.argv[1]).resolve()),sort_keys=True,indent=2))
