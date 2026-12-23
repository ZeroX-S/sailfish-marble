#!/usr/bin/env python3
"""Apply the ADC overlay to a copy and compare every other property."""
import sys,hashlib,subprocess as sp,re,json
from pathlib import Path
src,base,vendor,output=map(Path,sys.argv[1:])
def read(*args):
    return sp.check_output(args,text=True).strip()
def sha(f):return hashlib.sha256(f.read_bytes()).hexdigest()
raw=vendor.read_text()
node='/soc@0/spmi@c400000/pmic@0/adc@3100'
assert read('fdtget',base,node,'compatible')=='qcom,spmi-adc7'
assert not read('fdtget','-l',base,node)
output.mkdir(exist_ok=True)
overlay=output/'marble-adc.dtbo'
new=output/'offline-only.dtb'
sp.run(['dtc','-@','-I','dts','-O','dtb',src,'-o',overlay],check=True)
sp.run(['fdtoverlay','-i',base,'-o',new,overlay],check=True)
def props(dtb):
    result={}
    stack=[]
    for line in read('dtc','-qqq','-s','-I','dtb','-O','dts',dtb).splitlines():
        line=line.strip()
        if line.endswith(' {'):
            stack.append(line[:-2].strip('/'))
        elif line=='};':stack.pop()
        elif stack and line:
            k='/'.join(stack+[line.split(' ',1)[0].strip(';')])
            assert k not in result,k
            result[k]=line
    return result
old,cur=props(base),props(new)
assert all(cur.get(k)==v for k,v in old.items())
delta=sorted(set(cur)-set(old))
expected=[]
for sid,pmic in [(0,'pmk8350'),(1,'pm8350'),(3,'pm8350b'),(4,'pmr735a')]:
    assert 'qcom,'+pmic in read('fdtget',base,node.rsplit('/pmic@',1)[0]+'/pmic@'+str(sid),'compatible').split()
    name=pmic+'_die_temp'
    block=re.search(r'\b'+name+r'\s*\{([^}]+)\}',raw)[1]
    reg=int(re.search(r'reg = <(0x[\da-f]+)>',block)[1],16)
    assert reg==sid*256+3 and 'qcom,pre-scaling = <0x01 0x01>' in block
    loc=node+'/channel@'+format(reg,'x')
    assert read('fdtget',new,loc,'label')==name
    assert int(read('fdtget','-t','x',new,loc,'reg'),16)==reg
    assert read('fdtget',new,loc,'qcom,pre-scaling')=='1 1'
    expected.extend(loc+'/'+k for k in ('reg','label','qcom,pre-scaling'))
assert sorted(expected)==delta
print(json.dumps(dict(original_sha256=sha(base),vendor_dts_sha256=sha(vendor),overlay_sha256=sha(overlay),
                      original_properties=len(old),changed_existing=0,added=delta,hardware_test=False),indent=2))
