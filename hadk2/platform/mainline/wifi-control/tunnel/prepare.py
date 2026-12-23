"""Prepare a fixed private network lab for the current Marble boot. No live profiles."""
import sys,os,tarfile,subprocess,io,re,json,hashlib
from pathlib import Path
from compression import zstd
from tools import need,sha,tool
HERE=Path(__file__).resolve().parent
MODULES=('wireguard','ip6_udp_tunnel','udp_tunnel','libchacha20poly1305','libpoly1305','libcurve25519','libchacha')
def drivers(d,extra=()):
    src=d.parent/'strict-halium/r56-release/marble-linux-7.2.8-r56-aarch64.tar.zst'
    with src.open('rb') as f:need(hashlib.file_digest(f,'sha256').hexdigest()=='c9de66232eebbda36ec54a9d355868fd0642dedf2562173a6ffbdfef149f7dab','R56')
    prior=(d.parent/'hadk-after11-20261218/modules.log').read_bytes()
    need(sha(prior)=='9b0ea1320d950ccfe831aaa131bb03556391f64cc5d0207489d1717d32a2361f','previous inventory')
    live=(d/'kernel.log').read_text()
    pins={};paths={}
    for module in MODULES+extra:
        check,=re.findall('^driver='+module+r'\|sha=([a-f0-9]{64})\|loaded=0\|ver=7.2.8 SMP preempt mod_unload aarch64\|depends=[^\n]*$',live,re.M)
        target,=re.findall('^'+check+r'  [.]/(kernel/[a-zA-Z0-9_/]+/'+module+r'[.]ko)$',prior.decode(),re.M)
        paths['./lib/modules/7.2.8/'+target+'.zst']=(module,check)
    with zstd.ZstdFile(src,'rb') as dec,tarfile.open(fileobj=dec,mode='r|',bufsize=262144,stream=True) as tar:
        for obj in tar:
            if obj.name not in paths:continue
            name,pin=paths[obj.name]
            need(name not in pins and obj.isfile() and obj.size<200000,'kernel input')
            with tar.extractfile(obj) as f:
                data=zstd.decompress(f.read())
                need(sha(data)==pin and b'vermagic=7.2.8 SMP preempt mod_unload aarch64' in data,name)
            pins[name]=(pin,obj.name[1:-4])
    need(set(pins)==set(MODULES+extra),'all kernel modules')
    return pins
def pack(d,action,folder,plugin=None):
    need(action in ('inspect','stack'),'scenario')
    record=tool(d,False)
    need(record==json.loads((d/'tool.json').read_text()),'wg tools')
    pins=drivers(d,('veth',) if action=='stack' else ())
    body=(HERE/'job.sh').read_text()
    files={'tools.rpm':(d/record['rpm']).read_bytes(),'job':body.encode(),'isolate':(HERE/'isolate.sh').read_bytes()}
    files['module.list']=''.join(h+'  '+f+'\n' for h,f in pins.values()).encode()
    for x in sorted(HERE.glob('*.inc')):files[x.name]=x.read_bytes()
    if action=='stack' and plugin is None:
        # Keep the ordinary stock path on the previously working IPv4 profile.
        # The recorded downstream dual-stack failure is replayed offline only.
        raw=files['job'].replace(b',fd00:45::2/64',b'').replace(b',fd00:45::/64',b'')
        files['job']=raw.replace(b'WireGuard.DisableIPv6=false',b'WireGuard.DisableIPv6=true')
        peer=files['peer.inc'].decode().replace(',fd00:45::2/128','').replace(
            'remote ip -6 addr add fd00:45::1/64 dev peerwg nodad\n','')
        peer=peer[:peer.index('stage=ipv6')]+peer[peer.index('stage=app-dns'):]
        files['peer.inc']=peer.encode()
    if plugin is not None:
        from patched import provision,staged
        need(action=='stack','plugin requires full isolation')
        if plugin.startswith('pack'):staged(d,files,plugin)
        else:provision(d,files,plugin)
    files['hashes']=''.join(sha(b)+'  '+k+'\n' for k,b in files.items()).encode()
    with io.BytesIO() as out:
        with tarfile.open(fileobj=out,mode='w',format=tarfile.USTAR_FORMAT) as t:
            for k,b in files.items():
                g=tarfile.TarInfo(k);g.size=len(b);g.mode=0o600
                t.addfile(g,io.BytesIO(b))
        archive=out.getvalue()
    script=(HERE/'test.sh').read_text().replace('INPUT_HASH',sha(archive)).replace('TRIAL_MODE',action)
    if 'transaction' in files:
        start=script.index('"$bb" timeout -k 3 65')
        end=script.index('[ "$init" = "$(baseline)" ]',start)
        script=script[:start]+'"$bb" timeout -k 3 74 taskset -c 0 nice -n 19 unshare --mount --fork --kill-child --propagation private /bin/sh transaction "$mode" "$net"\n'+script[end:]
        subprocess.run(['sh','-n'],input=files['transaction'],check=True)
    for txt in [script,files['job'].decode(),files['isolate'].decode(),*(v.decode() for k,v in files.items() if k.endswith('.inc'))]:
        subprocess.run(['sh','-n'],text=True,input=txt,check=True,timeout=4)
    if folder:
        folder.mkdir()
        (folder/'payload.tar').write_bytes(archive)
        (folder/'test.sh').write_text(script)
        for k,v in files.items():
            if k!='tools.rpm':(folder/k).write_bytes(v)
    return archive,script
if __name__=='__main__':
    os.umask(0o077);d=Path(sys.argv[1]).resolve()
    need(d.name=='tunnel-20261220' and not d.stat().st_mode&0o077,'dir')
    if sys.argv[2:]==['--drivers']:print(json.dumps(drivers(d,('veth',)),sort_keys=True,indent=2))
    else:
        need(re.fullmatch(r'(inspect|stack|fixed)[0-9]+',sys.argv[2]),'new trial')
        action=sys.argv[2].rstrip('0123456789')
        need(len(sys.argv)==(4 if action=='fixed' else 3),'[fixedN buildN]')
        data,script=pack(d,'stack' if action=='fixed' else action,d/sys.argv[2],sys.argv[3] if action=='fixed' else None)
        print('payload='+sha(data)+'|bytes='+str(len(data)))
