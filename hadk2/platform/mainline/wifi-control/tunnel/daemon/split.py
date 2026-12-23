"""Stricter dual-stack split routing and reconnect gate."""
from gateway import candidate
from exercise import (HERE,sys,os,Path,artifacts,inputs,raw,single,need,sha,save,bundle,re)
def split_inputs(d,tag,prefix,rounds,linked=None):
    outputs=linked if linked else {**artifacts(d,'link2'),'dual-fixed':candidate(d,tag)}
    _,_,files=inputs(d,outputs,'dual-fixed',prefix,rounds)
    files.pop('hashes')
    network=single(files['network.inc'].decode(),'manager_artifact=dual-fixed','manager_artifact=split-fixed')
    network=single(network,'plugins/vpn.c,src/inet.c','plugins/vpn.c,src/inet.c,src/connection.c')
    files['network.inc']=network.encode()
    observe=files['observe.inc'].decode().rstrip()
    need(observe.endswith('}'),'inspect')
    files['observe.inc']=(observe[:-1]+'''
 if [ "$foreign:$adjacent:$total" != 0:0:0 ];then return 97;fi
 n=$(grep -c 'skip split VPN default type' cm.log ||:)
 f=$(grep -c 'set_network_route().*network fd00:45:: .*netmask MBITS' cm.log||:)
 echo "split_guard=$n|correct_prefix=$f"
 [ "$n" -gt 0 ] && [ "$f" -gt 0 ] ||return 98
}
'''.replace('MBITS',str(prefix))).encode()
    peer=single(files['peer.inc'].decode(),'health data','''health data
test "$(ip -4 route show default|wc -l)" = 1
ip -4 route show default |grep -q 'dev ethtrial '
test -z "$(ip -6 route show default)"
echo "split_kept=1|ethernet=ipv4|ipv6_default=0|stage=data"''')
    peer=single(peer,'echo "round=$round|phase=end"','''if grep -iqE 'transport gone|glib-critical|cannot (get|set) IPv[46] network|adding host route failed|cannot add network route' cm.log;then exit 100;fi
echo "round=$round|phase=end"''')
    files['peer.inc']=peer.encode()
    return bundle(files)
if __name__=='__main__':
    os.umask(0o077)
    need(len(sys.argv)==6 and re.fullmatch('case[0-9]+',sys.argv[2]),'DIR caseN gatewayN PREFIX ROUNDS')
    d=Path(sys.argv[1]).resolve()
    tag=sys.argv[3]
    prefix,rounds=map(int,sys.argv[4:6])
    save(d/sys.argv[2],dict(tag=tag,role='split-fixed',prefix=prefix,rounds=rounds),*split_inputs(d,tag,prefix,rounds))
