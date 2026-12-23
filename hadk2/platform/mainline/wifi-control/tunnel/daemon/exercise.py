"""Build only a private reproducible handset experiment. No SSH or system service commands here."""
from link import (HERE,PARENT,raw,sha,need,Path,sys,re,os,json,subprocess,single,
                  TARGETS,prepare)
from prepare import drivers,tool
import tarfile,io
def artifacts(d,tag):
    need(re.fullmatch(r'link[0-9]+',tag),'link directory')
    root=d/tag
    log=raw(root/'build.log').decode()
    groups=json.loads(raw(root/'groups.json'))
    _,data,recipe=prepare(d,groups)
    need(recipe==raw(root/'compile.sh').decode(),'link recipe')
    manifest=raw(root/'inputs.sha256').decode().splitlines()
    for k,b in data.items():
        need(sha(b)+'  source/'+k in manifest and raw(root/'source'/k)==b,k)
    need('private_build_cleaned=yes|rc=0\n' in log and log.endswith('exit=0\n') and
         'ipv6_masks=128|noncontiguous_refused=127|other_refused=5\n' in log,'link status')
    results={k:raw(root/k) for k in TARGETS}
    for k,b in results.items():
        need(sha(b)+'  '+k in log.splitlines() and b[:6]==b'\x7fELF\x02\x01' and b[18:20]==b'\xb7\0','ELF '+k)
        if k!='route-view':need('abi='+k+'|public_names=equal|needed=equal|rpath=none|bind_now=yes' in log,k)
    need(len(set(results.values()))==4,'same targets')
    return results
def prepare_peer(prefix,rounds):
    peer=(PARENT/'peer.inc').read_text()
    peer=single(peer,'stage=base-dns','stage=base-dns\n. /run/observe.inc\nresolver_state base')
    peer=single(peer,'stage=app-dns','stage=app-dns\nresolver_state up')
    peer=single(peer,'health closed','health closed\nresolver_state down')
    if prefix:
        peer=single(peer,'stage=ipv6','stage=ipv6\ncheck_six')
    else:
        peer=single(peer,',fd00:45::2/128','')
        peer=single(peer,'remote ip -6 addr add fd00:45::1/64 dev peerwg nodad\n','')
        peer=peer[:peer.index('stage=ipv6')]+'''[ -z "$(ip -o -6 addr show dev wg0 scope global)" ]
echo 'scope6=off|global=absent'
'''+peer[peer.index('stage=app-dns'):]
    peer=single(peer,'stage=connect\n', '''for round in ROUNDS;do
echo "round=$round|phase=start"
if [ "$round" != 1 ];then
 [ ! -d /sys/class/net/wg0 ]
 dd if=/dev/urandom of=content/sample bs=1024 count=16 2>/dev/null
 ! cmp -s unforced content/sample || exit 101
 remote wg set peerwg peer "$(cat client.pub)" remove
 remote wg set peerwg peer "$(cat client.pub)" allowed-ips CLIENT_RANGE
 [ "$(remote wg show peerwg transfer|awk '{print $2,$3}')" = '0 0' ] ||exit 102
fi
echo "payload_sha=$(sha256sum content/sample|cut -c1-64)"
stage=connect
'''.replace('ROUNDS','1 2' if rounds==2 else '1').replace('CLIENT_RANGE','198.18.45.2/32'+(',fd00:45::2/128' if prefix else '')))
    peer=single(peer,'remote ip link del peerwg','''echo "round=$round|phase=end"
done
remote ip link del peerwg''')
    if prefix:
        peer=single(peer,"grep -cF 'fd00:45::2/64'","grep -cF 'fd00:45::2/"+str(prefix)+"'")
    return peer.replace('::1/64','::1/'+str(prefix))
def inputs(d,results,role,prefix,rounds):
    need(role in TARGETS[:3] and prefix in (0,64,73) and rounds in (1,2),'profile')
    old=d.parent/'tunnel-20261220'
    record=tool(old,False)
    pins=drivers(old,('veth',))
    files={'tools.rpm':raw(old/record['rpm']),'connmand':results[role],'route-view':results['route-view'],
           'lookup.inc':raw(PARENT/'lookup.inc'),
           'module.list':''.join(h+'  '+f+'\n' for h,f in pins.values()).encode()}
    job=(PARENT/'job.sh').read_text()
    if not prefix:
        job=job.replace(',fd00:45::2/64','').replace(',fd00:45::/64','').replace('WireGuard.DisableIPv6=false','WireGuard.DisableIPv6=true')
    else:
        job=job.replace('::2/64','::2/'+str(prefix)).replace('::/64','::/'+str(prefix))
    files['job']=job.encode()
    iso=single((PARENT/'isolate.sh').read_text(),'cp job "$r/run/"','''cp job "$r/run/"
[ ! -e "$r/usr/lib64/connman/plugins" ] && [ "$(stat -f -c %T "$r/run")" = tmpfs ]
install -m755 connmand "$r/run/connmand"
install -m755 route-view "$r/run/route-view"
''')
    files['isolate']=iso.encode()
    network=(PARENT/'network.inc').read_text()
    network=single(network,'exec /usr/sbin/connmand -n','exec /run/connmand -n')
    network=single(network,'--debug=src/plugin.c,src/provider.c','--debug=src/plugin.c,src/provider.c,plugins/vpn.c,src/inet.c')
    network=single(network,"echo 'connman=online",'''[ "$(readlink /proc/"$cm"/exe)" = /run/connmand ]
[ "$(sha256sum /proc/"$cm"/exe|cut -c1-64)" = BINPIN ]
[ "$(grep -c 'connman_provider_driver_register()' cm.log ||:)" = 1 ] ||exit 77
echo "manager_artifact=ROLE|sha=BINPIN|path=tmpfs|pid=$cm|plugins=19|injected_plugins=0"
echo 'connman=online'''.replace('ROLE',role).replace('BINPIN',sha(files['connmand'])))
    files['network.inc']=network.encode()
    files['peer.inc']=prepare_peer(prefix,rounds).encode()
    observe=(HERE/'observe.inc').read_text()
    files['observe.inc']=observe.replace('MBITS',str(prefix)).replace('OUTSIDE','fd00:45::80:0:0:1' if prefix==73 else 'fd00:45:0:1::1').encode()
    return bundle(files)

def bundle(files):
    need('hashes' not in files,'manifest present')
    files['hashes']=''.join(sha(b)+'  '+k+'\n' for k,b in files.items()).encode()
    with io.BytesIO() as out:
        with tarfile.open(fileobj=out,mode='w',format=tarfile.USTAR_FORMAT) as t:
            for k,b in files.items():
                g=tarfile.TarInfo(k);g.size=len(b);g.mode=0o600
                t.addfile(g,io.BytesIO(b))
        archive=out.getvalue()
    script=(PARENT/'test.sh').read_text().replace('INPUT_HASH',sha(archive)).replace('TRIAL_MODE','stack')
    return archive,script,files
def write(d,trial,tag,role,prefix,rounds):
    need(re.fullmatch('case[0-9]+',trial),'run name')
    folder=d/trial
    record=dict(tag=tag,role=role,prefix=prefix,rounds=rounds)
    archive,script,files=inputs(d,artifacts(d,tag),role,prefix,rounds)
    save(folder,record,archive,script,files)

def save(folder,record,archive,script,files):
    for body in [script.encode(),files['isolate'],files['job'],*(v for k,v in files.items() if k.endswith('.inc'))]:
        subprocess.run(['sh','-n'],input=body,check=True,timeout=5)
    folder.mkdir()
    (folder/'payload.tar').write_bytes(archive)
    (folder/'test.sh').write_text(script)
    for k,v in files.items():
        if k not in ['tools.rpm','connmand','route-view']:(folder/k).write_bytes(v)
    (folder/'case.json').write_text(json.dumps(record,sort_keys=True)+'\n')
    print('case='+folder.name+'|type='+record['role']+'|bytes='+str(len(archive))+'|digest='+sha(archive))
if __name__=='__main__':
    os.umask(0o077)
    need(len(sys.argv)==7,'DIR caseN linkN ROLE PREFIX ROUNDS')
    write(Path(sys.argv[1]).resolve(),*sys.argv[2:5],int(sys.argv[5]),int(sys.argv[6]))
