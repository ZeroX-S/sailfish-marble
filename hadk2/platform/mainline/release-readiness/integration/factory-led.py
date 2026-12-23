#!/usr/bin/env python3
"""Separate Marble factory-board declarations from shared reference designs."""
from pathlib import Path
import runpy,json,struct,hashlib,sys
fn=runpy.run_path(str(Path(__file__).resolve().parents[2]/'build-fit-ram-boot.py'))['fit_properties']
b=Path(sys.argv[1]).read_bytes()
if hashlib.sha256(b).hexdigest()!='db0337c910ab252b5b0140099732a7b0460c3045eae528f14e781f33b8028f0d':raise ValueError('stock DTBO hash')
magic,total,hsize,esize,count,off,page,version=struct.unpack_from('>8I',b)
if magic!=0xd7b7ab1e or count!=38 or total>len(b):raise ValueError('DTBO directory')
rows=[]
for i in range(count):
    n,start=struct.unpack_from('>2I',b,off+i*esize)
    if start+n>total:raise ValueError('overlay offset')
    tree=fn(b[start:start+n])
    model=bytes(tree.get('/model',b'')).rstrip(b'\0').decode()
    if not (model.startswith('Marble ') or 'Ukee ' in model):continue
    keys=[k[:-len('/compatible')] for k,v in tree.items() if k.endswith('/compatible') and v==b'qcom,tri-led\0']
    if len(keys)!=1:raise ValueError((model,keys))
    prefix=keys[0]
    def part(k):return bytes(tree[prefix+'/'+k])
    def num(k):return struct.unpack('>I',part(k))[0]
    item={'index':i,'name':model,'board_id':bytes(tree.get('/xiaomi,miboard-id',b'')).hex(),
          'node':prefix,'register':hex(num('reg')),'channels':{}}
    for name in ['red','green','blue']:
        ref,ch,period=struct.unpack('>III',part(name+'/pwms'))
        if part(name+'/label')!=name.encode()+b'\0':raise ValueError(name)
        item['channels'][name]=dict(channel=ch,period=period,source=num(name+'/led-sources'),
                trigger=part(name+'/linux,default-trigger').rstrip(b'\0').decode())
    rows.append(item)
if [r['index'] for r in rows]!=[13,20,21,22,23]:raise ValueError('board list')
if len({json.dumps(r['channels'],sort_keys=True) for r in rows})!=1:raise ValueError('distinct reference channels')
print(json.dumps(dict(images=count,marble_and_reference=rows,shared_description=True,physical_led_confirmed=False),indent=2))
