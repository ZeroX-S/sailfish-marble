#!/usr/bin/env python3
"""Compose the trace after checking the exact symbol locations from signed inputs."""
import sys,subprocess,struct,hashlib,re,json,os
from pathlib import Path
here=Path(__file__).resolve().parent
def need(ok,k):
    if not ok:raise ValueError(str(k))
def sha(b):return hashlib.sha256(b).hexdigest()
RPM={'ad':'42955b9928b3117523a562acfad47a5eba1aab98126388116ca62e9d700fdd2e',
     'ch':'c28f323a0bb899481511ccd4b2997534797c8144762ee30a44a5c52bef486457'}
RPM['hy']=RPM['ad']
EMITTER='_ZN11DataEmitterI13TimedUnsignedE11pushNewDataEv'
# Exact 0.15.3-1.18.1 channel only. The optimized DataEmitter includes
# a copy of the comparison. Verify the instruction sequence as well as ELF.
DELTA={'als_input':0xac,'als_publish':0xc4}
SYMS={'als_input':EMITTER,'als_publish':EMITTER,'als_start':'_ZN16HybrisAlsAdaptor11startSensorEv',
 'als_stop':'_ZN16HybrisAlsAdaptor10stopSensorEv',
 'als_lux':'_ZNK23ALSSensorChannelAdaptor3luxEv',
 'als_sample':'_ZN16HybrisAlsAdaptor13processSampleERK15sensors_event_t',
 'als_activate':'_ZN23HybrisBackendBinderHidl9setActiveEib',
 'als_emit':'_ZThn168_N16ALSSensorChannel8emitDataERK13TimedUnsigned',
 'als_direct':'_ZN16ALSSensorChannel8emitDataERK13TimedUnsigned',
 'als_begin':'_ZN16ALSSensorChannel5startEv','als_end':'_ZN16ALSSensorChannel4stopEv'}
def offsets(b):
    need(b[:7]==b'\x7fELF\x02\x01\x01' and struct.unpack_from('<HH',b,16)==(3,183),'ELF')
    ph,sh=struct.unpack_from('<QQ',b,32)
    ps,pn,ss,sn=struct.unpack_from('<4H',b,54)
    need(ps==56 and ss==64 and 1<=pn<128 and 1<=sn<128,'ELF tables')
    loads=[struct.unpack_from('<IIQQQQQQ',b,ph+i*ps) for i in range(pn)]
    sections=[struct.unpack_from('<IIQQQQIIQQ',b,sh+i*ss) for i in range(sn)]
    tab,=[s for s in sections if s[1]==11]
    strings=sections[tab[6]]
    names=b[strings[4]:strings[4]+strings[5]]
    entries={}
    for index,info,vis,n,v,size in struct.iter_unpack('<IBBHQQ',b[tab[4]:tab[4]+tab[5]]):
        if (info&15)!=2 or not n:continue
        k=names[index:names.index(b'\0',index)].decode()
        if k in SYMS.values():
            found,=[v-va+o for kind,flags,o,va,_,length,_,_ in loads
                     if kind==1 and (flags&1) and va<=v and v+size<=va+length]
            need(found%4==0 and size>=4 and k not in entries,k)
            entries[k]=found
    return entries
def compose(d):
    s=(here/'session.sh').read_text().split('# Single-client baseline')[0]+(here/'observe.sh').read_text()
    locations={}
    for kind,key in RPM.items():
        rpm=d.parent/'signatures-20261219/packages'/(key+'.rpm')
        need(sha(rpm.read_bytes())==key,key)
        name,=re.findall('^'+kind+'=(/usr/[^\\n ]+)$',s,re.M)
        data=subprocess.check_output(['bsdtar','-xOf',rpm,'.'+name],timeout=4)
        need(sha(data)+'  '+name in s.splitlines(),name)
        syms=offsets(data)
        if kind=='ch':
            offset=syms[EMITTER]+DELTA['als_input']
            need(struct.unpack_from('<8I',data,offset)==(
                 0xb9400823,0xaa1603e0,0xb9410ac4,0x52800202,
                 0x6b04007f,0x54000080,0xb9010ac3,0x97fff996),'inline ALS comparison')
        for point,off in re.findall(r'^probe (als_[a-z]+) "\$'+kind+r':(0x[a-f0-9]+)"',s,re.M):
            need(point not in locations and syms[SYMS[point]]+DELTA.get(point,0)==int(off,16),point)
            locations[point]={'plugin':name,'sha256':sha(data),'offset':off,'symbol':SYMS[point]}
    need(locations.keys()==SYMS.keys(),'coverage')
    subprocess.run(['sh','-n'],input=s,text=True,timeout=3,check=True)
    return s,locations
if __name__=='__main__':
    os.umask(0o077)
    d=Path(sys.argv[1]).resolve()
    tag=sys.argv[2];need(re.fullmatch(r'events[0-9]+',tag),tag)
    script,data=compose(d)
    for k,blob in [('sh',script),('json',json.dumps(data,sort_keys=True,indent=2)+'\n')]:
        with (d/(tag+'.'+k)).open('x') as f:f.write(blob)
    print(sha(script.encode()),len(data))
