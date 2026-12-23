"""Replay handset evidence. Preserve failed sessions and distinguish callback tests."""
from prepare import HERE,pack,drivers,sha,need,Path,json,re,sys
from plugin import inputs
from package import recipe
from dns import generate
import os
BOOT='717ffe79-92d6-44ea-80ed-e52a7fd3abc7'
HOST='3ce93aee0b7116a56d90a830982937a2e79becea27d8f8797d9ad9524dc2e50e'
MODULES='35c3960da6e1d6654d2941057b7691299f126a4f879466fc73f5cad3301f61ed'
RPM='743c1bd23343af8089f47dfc6a704861339a938c5951d65eb58dc1cae9082b67'
IDENT='adaptation-marble-connman-vpn-1.40+git44-1.aarch64|f7b069d3c3cba4696dd7c09dd4b18b849b89e2ab'
BINARY='8fca32d49cb47fc558ab0681e671357360a98937c17391945540fa8ecab77671'
DRV='veth wireguard ip6_udp_tunnel udp_tunnel libchacha20poly1305 libpoly1305 libcurve25519 libchacha 8021q garp mrp stp llc'.split()
def exact(txt,*items):
    lines=txt.splitlines()
    for item in items:need(lines.count(item)==1,item)
def one(txt,pattern):
    items=re.findall('^'+pattern+'$',txt,re.M)
    need(len(items)==1,pattern)
    return items[0]
def continuity(text,last):
    items=re.findall(r'^(?:module_set|boot|owner|links|route4|route6|failed)=.+$',text,re.M)
    need(len(items)==28 and items[1:14]==items[14:27] and items[0]==items[27],'network changed')
    need(items[0]=='module_set='+MODULES+'|loaded=138' and items[1]=='boot='+BOOT+'|taint=4612|wifi=1|bl=4'
        and items[13]=='failed=0','host')
    for k in items[2:13]:need(k in last.splitlines(),k)
    need(re.findall(r'^released=(\w+)$',text,re.M)==DRV,'modules')
    need(not re.search(r'^.*(?:PrivateKey=|PublicKey=|PresharedKey=|[a-zA-Z0-9/+]{43}=($|\s))',text,re.M),'unexpected key material')
def trial(s,tag,key,final,patched):
    continuity(s,final)
    run,payload=one(s,r'run=(mbl-net[.]\w+)\|mode=stack\|payload=(\w{64})')
    need(payload==key and 'incomplete=' not in s and 'manager=unavailable' not in s,'trial complete')
    need(one(s,r'phone_probe_exit=0\|log=tunnel-(\w+)-\d{8}-\d{6}[.]log')==tag,'exit')
    exact(s,'namespace=private|pid=1|links=lo|physical_devices=0|root=tmpfs|home=empty',
      'peers=2|initial_links=1,1|underlay=veth|physical_links=0','connman=online|private_underlay=1|profile=static',
      'reply_type=a(oa{sv})|connections=1','profile=found|id=local|key_output=none',
      'policy=ordinary_uid|manager_access=denied|secrets=0','before=idle|default_route=ethtrial',
      'builtin_excluded='+str(int(patched))+'|plugin_ignored=0|device_plugins=0|registered=1',
      'state="State" s "ready"','client_address=198.18.45.2/24','path=wg0',
      'driver=wireguard|ports=ok|server_id=matched|client_id=matched|target=wg0|underlay=ethtrial',
      'handshake=1','2 packets transmitted, 2 packets received, 0% packet loss','dns=private|matched=1',
      'app_fetch=ok|uid=100000|forced_route=0|forced_dns=0|bound=0|bytes=16384',
      'body_equal=1|bytes=16384','reverse=2 packets transmitted, 2 packets received, 0% packet loss',
      'state="State" s "idle"','path=ethtrial','disconnected=1|underlay_restore=1|wg_links=0',
      'inner=0|mode=stack','cleanup=0|mode=stack|end='+BOOT,
      'mark=initial|glib=0|table=0|v6=0|v4=0|host=0',
      'mark=closed|glib=1|table=1|v6='+str(int(patched))+'|v4=0|host=0','condition=g_hash_table_foreach: assertion')
    pid=one(s,r'vpnd=(\d+)\|plugin=wireguard\|system_bus=private')
    resolver=one(s,r'resolved=active\|uid=998\|pid=(\d+)\|stub=present')
    core,vp,dns=one(s,r'live=connmand,(\d+)\|vpnd=(\d+)\|resolved=(\d+)\|private_link_down=1')
    need(vp==pid and dns==resolver and len({core,vp,dns})==3 and
         re.findall(r'^base6=0\|manager_running=(\d+)$',s,re.M)==[core]*3,'private processes')
    need(s.count('manager="State" s "online"\n')==3 and s.count('"Nameservers" as 1 "198.18.45.1"\n')==2,'server state')
    dns_results=re.findall(r'^resolved=(\w+)\|address=(\w+)\|exit=(\d+)$',s,re.M)
    need(dns_results==[('first','matched','0'),('absent','absent','2'),('inside','matched','0'),
                       ('recovered','matched','0'),('withdrawn','absent','2')] and s.count('resolver=127.0.0.53\n')==5,'DNS')
    order=['resolved=absent','state="State" s "ready"','path=wg0','handshake=1','resolved=inside','app_fetch=ok',
            'body_equal=1','reverse=2 packets','mark=data','state="State" s "idle"','path=ethtrial','mark=closed','resolved=withdrawn','disconnected=1','inner=0','released=veth','cleanup=0']
    loc=[s.index(i) for i in order]
    need(sorted(loc)==loc,'handoff order')
    down,up=map(int,one(s,r'down=(\d+)\|up=(\d+)'))
    peerdown,peerup=map(int,one(s,r'peer_down=(\d+)\|peer_up=(\d+)'))
    need(up==peerdown>0 and down==peerup>=32768,'wireguard byte counters')
    if patched:
        exact(s,'private_install='+IDENT+'|old=800|new=801|unrelated=800|root=tmpfs|hosts=0',
           'plugin=marble_vpn|source=tmpfs|sha='+BINARY+'|selection=marble_vpn',
           'ipv6_present=1','ipv6_route=1','ipv6=2 packets transmitted, 2 packets received, 0% packet loss',
           'rollback=800|sha='+HOST+'|files=absent|active_hosts_unchanged=1|test_status=0',
           'conflict=0|critical=1|late6=1')
        need(s.index('inner=0|mode=stack')<s.index('rollback=800')<s.index('released=veth'),'cleanup order')
    else:need('private_install=' not in s and 'plugin=marble_vpn' not in s and 'ipv6=' not in s,'unmodified IPv4 control')
    return dict(run=run,tag=tag,dual_stack=patched,transport='two network namespaces on physical phone',input=key,
        inside_dns=True,negative_dns_checks=2,local_http_bytes=32768,download=down,upload=up,
        managed_by_connman=True,reverse_packets=2,post_disconnect_glib=1,initial_v6_route_warning=int(patched),
        modules_restored=13,rollback_headers=800 if patched else None,host_network_unchanged=True,
        logs_sha256=sha(s.encode()))
def compare(d):
    last=(d/'final.log').read_text()
    exact(last,'headers=800|digest='+HOST,'module_set='+MODULES+'|loaded=138',
       'wifi=1|panel=4|taint=4612|failed=0','remaining=0|production_vpn_package=absent|end='+BOOT,
       'bluez=Powered|b false','bluez=Pairable|b false','bluez=Discovering|b false','bluez=Discoverable|b false',
       'audio11=preserved|top_legacy=Y|tdm_endpoint=2|pulse=14539|lipstick=14607')
    need(last.count('.ko: OK\n')==6,'audio')
    def log(tag):return (d/tag/'run.log').read_text()
    need('reply_type=a(oa{sv})|connections=0' in log('inspect2') and 'profile=found' in log('inspect3') and
       (d/'inspect2/job').read_text().replace('/marble.config','/vpn_marble.config')==(d/'inspect3/job').read_text(),'profile regression')
    need('total=138|wifi=1' in (d/'release.log').read_text() and (d/'release.log').read_text().count('released=')==5,'early cleanup')
    for tag in ('stack7','stack8'):
        s=log(tag)
        exact(s,'private_manager_exit=134','manager=unavailable','dns_result=51','incomplete=51|step=app-dns',
            'handshake=1','ipv6=2 packets transmitted, 2 packets received, 0% packet loss')
        need(s.count('module_set='+MODULES+'|loaded=138')==2 and 'cleanup=51|' in s,'control cleanup')
    need('registered=2' in log('fixed6') and 'transport gone' in log('fixed6') and 'incomplete=57|step=connect' in log('fixed6'),'selection control')
    need((d/'pack1/route.rpm').read_bytes()==(d/'pack2/route.rpm').read_bytes(),'two packages')
    for folder in ['pack1','pack2']:
        package=d/folder
        need((package/'compile.sh').read_text()==recipe() and sha((package/'route.rpm').read_bytes())==RPM,'packaging')
        exact((package/'build.log').read_text(),'package='+IDENT,'scriptlets=0|triggers=0|network=isolated',RPM+'  route.rpm','exit=0')
    _,_,src=inputs(d)
    dns,pins=generate(d)
    need(pins==json.loads((d/'dns1/pins.json').read_text()),'DNS source')
    for name,content in dns.items():need((d/'dns1'/name).read_bytes()==content,name)
    test=(d/'dns1/build.log').read_text()
    exact(test,'model=resolver|cpu=0|jobs=1|units=1|tmpfs=1|network=isolated',
         'baseline=24|assertions=24|incomplete=24','fixed=448|passes=1792|assertions=0|left=0',
         sha((d/'dns1/trial').read_bytes())+'  trial','private_build_cleaned=yes|rc=0','exit=0')
    results=[];bad=0
    for label,selection in [('stack9',None),('fixed9','pack2'),('fixed10','pack1')]:
        data,script=pack(d,'stack',None,selection)
        folder=d/label
        need(data==(folder/'payload.tar').read_bytes() and script==(folder/'test.sh').read_text(),'reconstructed trial')
        raw=log(label);key=sha(data)
        results.append(trial(raw,label,key,last,bool(selection)))
        markers=['owner=311','wifi=1|bl=4','rules=','manager_running=','profile=found','handshake=1',
                 'resolved=inside','resolved=withdrawn','forced_dns=0','server_id=matched','registered=1',
                 'peers=2','body_equal=1','released=8021q','module_set=','manager_access=denied','peer_down=',
                 'reverse=2','private_link_down=1','cleanup=0|mode=stack','condition=g_hash_table_foreach']
        if selection:markers+=['private_install=','rollback=800','ipv6_present=1','ipv6_route=1','ipv6=2 packets','selection=marble_vpn']
        for marker in markers:
            need(marker in raw,marker)
            try:trial(raw.replace(marker,'broken=',1),label,key,last,bool(selection))
            except (ValueError,IndexError):bad+=1
            else:raise ValueError('accepted '+marker)
    need(len({v['run'] for v in results})==3 and results[1]['input']==results[2]['input'],'test isolation')
    return dict(boot=BOOT,headers=800,audio=11,feature='WIFI-04',plugin=BINARY,release_rpm=RPM,route_source=src,
         tests=results,negative_checks=bad,original_manager_exit=134,original_dual_stack_failed=True,
         profile_prefix_verified=True,temporary_install_cycles=2,packages_equal=True,disconnected_glib_issue=True,
         dns_source=pins,dns_native_control=24,dns_native_candidate=448,application_dns_only_in_lab=True,
         remote_vpn_tested=False,production_installed=False,services_restarted=False,release_accepted=False)
if __name__=='__main__':
    os.umask(0o077)
    print(json.dumps(compare(Path(sys.argv[1]).resolve()),sort_keys=True,indent=2))
